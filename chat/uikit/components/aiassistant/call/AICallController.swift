import AtomicXCore
import Foundation
import ImSDK_Plus

protocol AICallControllerDelegate: AnyObject {
    func callController(_ controller: AICallController, didChangeState state: AICallState)
    func callController(_ controller: AICallController, didChangeTranscript entries: [AICallTranscriptEntry])
    func callController(_ controller: AICallController, didUpdateAudioLevel level: Float)
    func callController(_ controller: AICallController, didEncounterError error: AICallError)
    func callControllerDidFailListening(_ controller: AICallController)
    func callControllerDidEnrollVoiceprint(_ controller: AICallController)
}

final class AICallController: NSObject {
    private let robotUserID: String
    private let config: AICallConfig
    private weak var delegate: AICallControllerDelegate?

    private lazy var asr = RealtimeASR(
        config: ChatRealtimeASRConfig(
            language: AICallConstants.asrLanguage,
            enableVoiceprintDenoise: config.enableVoiceprintDenoise,
            startTimeoutMs: AICallConstants.asrStartTimeoutMs
        ),
        listener: self
    )
    private lazy var advancedMsgListener = AICallAdvancedMsgListener(controller: self)

    private static let ttsPlaybackErrorCodes: ClosedRange<Int32> = -2004 ... -2001
    private let tts = TtsPlaybacker()
    private let audioLevelQueue = DispatchQueue(label: "io.trtc.chat.aicall.level", qos: .userInitiated)
    private var ttsGeneration = 0
    private var lastTtsProgress: TtsPlaybackProgress?
    private var hasStartedTTS = false
    private var ttsStartPending = false
    private var ttsRequestActive = false
    private var currentStreamEnded = false

    private let messageInputStore: MessageInputStore

    private var state: AICallState = .idle
    private var released = false
    private var muted = false
    private var pausedExternally = false
    private var startFailed = false

    private var sentences: [Int: String] = [:]
    private var stableUpTo = -1
    private var committedChunkCeiling = -1
    private var awaitingReply = false
    private var abandonedMsgIDs: [String] = []
    private var boundReplyTimestamp: TimeInterval = -1
    private var staleReplyPossible = false
    private var transcript: [AICallTranscriptEntry] = []
    private var aiEntryIndex = -1
    private var streamingMsgID: String?
    private var speechProgress: AICallSpeechProgress?

    private var replyTimeoutWork: DispatchWorkItem?
    private var speakingWatchdogWork: DispatchWorkItem?
    private var awaitingAsrForListening = false

    init(robotUserID: String, delegate: AICallControllerDelegate, config: AICallConfig = AICallConfig()) {
        let config = config.validated()
        self.robotUserID = robotUserID
        self.config = config
        self.delegate = delegate
        let conversationID = "c2c_\(robotUserID)"
        messageInputStore = MessageInputStore.create(conversationID: conversationID)
        super.init()
    }

    func start() -> Bool {
        guard !released else { return false }
        AIAssistantUsageReporter.reportInvokeCall()
        V2TIMManager.sharedInstance().addAdvancedMsgListener(listener: advancedMsgListener)
        asr.implementation.onLog = { AICallLog("[AICall] \($0)") }
        awaitingAsrForListening = true
        startNewASRSession()
        sendVoiceSessionPing(RobotControlMessages.voiceEnterAction)
        return true
    }

    func release() {
        guard !released else { return }
        released = true
        finalizeCurrentAIEntry()
        sendVoiceSessionPing(RobotControlMessages.voiceLeaveAction)
        cancelReplyTimeout()
        cancelSpeakingWatchdog()
        stopCurrentTTS()
        asr.implementation.cancel(stopCapture: true)
        V2TIMManager.sharedInstance().removeAdvancedMsgListener(listener: advancedMsgListener)
        setState(.idle)
    }

    func setMuted(_ newMuted: Bool) {
        guard !released, muted != newMuted else { return }
        muted = newMuted
        AICallLog("[AICall] muted -> \(newMuted)")
        if newMuted {
            abandonCurrentReply()
            asr.implementation.cancel(stopCapture: false)
            awaitingAsrForListening = false
            clearSentences()
            notifyTranscript()
            setState(.idle)
        } else if !pausedExternally {
            enterListening()
        }
    }

    func pause() {
        guard !released, !pausedExternally else { return }
        pausedExternally = true
        abandonCurrentReply()
        asr.implementation.cancel(stopCapture: true)
        awaitingAsrForListening = false
        clearSentences()
        notifyTranscript()
        setState(.idle)
    }

    func resume() {
        guard !released, pausedExternally else { return }
        pausedExternally = false
        guard !muted else { return }
        enterListening()
    }

    func retryListening() {
        guard !released, startFailed, !muted, !pausedExternally else { return }
        enterListening()
    }

    internal func debugSnapshot() -> String {
        let progress = lastTtsProgress
        return "state=\(state) muted=\(muted) paused=\(pausedExternally) released=\(released)\n"
            + "asrFailed=\(startFailed) stable=\(stableUpTo) committed=\(committedChunkCeiling)\n"
            + "awaitingReply=\(awaitingReply) reply=\(streamingMsgID ?? "-")\n"
            + "ttsPending=\(ttsStartPending) active=\(ttsRequestActive) generation=\(ttsGeneration)\n"
            + "played=\(progress?.playedMilliseconds ?? 0)ms decoded=\(progress?.synthesizedMilliseconds ?? 0)ms"
    }

    private func onAudioFrame(_ pcm: [Int16]) {
        guard !released, !muted, !pausedExternally else { return }
        if state == .speaking {
            delegate?.callController(self, didUpdateAudioLevel: lastTtsProgress?.audioLevel ?? 0)
            return
        }
        let generation = ttsGeneration
        audioLevelQueue.async { [weak self] in
            let level = Float(min(max(AICallController.rms(pcm) / AICallConstants.audioLevelFullScale, 0.0), 1.0))
            DispatchQueue.main.async {
                guard let self, !self.released, !self.muted, !self.pausedExternally,
                      self.ttsGeneration == generation, self.state != .speaking else { return }
                self.delegate?.callController(self, didUpdateAudioLevel: level)
            }
        }
    }

    private static func rms(_ pcm: [Int16]) -> Double {
        guard !pcm.isEmpty else { return 0 }
        var sum = 0.0
        for sample in pcm {
            let value = Double(sample)
            sum += value * value
        }
        return (sum / Double(pcm.count)).squareRoot()
    }

    private func startNewASRSession() {
        asr.startASR()
    }

    private func handleASRMessage(_ message: ChatRealtimeASRMessage) {
        guard !released, !pausedExternally, !muted else { return }
        let index = message.segmentIndex
        let text = message.sourceText
        if message.isCompleted {
            if state == .listening, !text.isEmpty, index > committedChunkCeiling {
                sentences[index] = text
                notifyTranscript(pendingUserText: joinedText())
            }
            return
        }
        guard index > committedChunkCeiling else { return }
        let stable = message.isSentenceStable
        switch state {
        case .listening:
            if !text.isEmpty {
                sentences[index] = text
            }
            if stable, sentences[index] != nil {
                stableUpTo = max(stableUpTo, index)
                if commitStableSentences() { return }
            }
            if !text.isEmpty {
                notifyTranscript(pendingUserText: joinedText())
            }
        case .thinking, .speaking:
            if !text.isEmpty {
                maybeBargeInFromASR(index: index, text: text, stable: stable)
            }
        case .idle:
            break
        }
    }

    private func maybeBargeInFromASR(index: Int, text: String, stable: Bool) {
        var probe = sentences
        probe[index] = text
        let candidate = probe.sorted { $0.key < $1.key }.map(\.value).joined()
        guard AICallBargeIn.shouldBargeIn(
            asrText: candidate,
            llmText: currentLLMText(),
            minChars: AICallConstants.minBargeInTextLength
        ) else {
            AICallLog("[AICall] asr \(state) ignored \"\(candidate)\"")
            return
        }
        sentences[index] = text
        if stable {
            stableUpTo = max(stableUpTo, index)
        }
        AICallLog("[AICall] asr barge-in (\(state)) \"\(candidate)\"")
        notifyTranscript(pendingUserText: joinedText())
        if state == .speaking {
            bargeIn()
        } else {
            interruptThinking()
        }
    }

    private func clearSentences() {
        sentences.removeAll()
        stableUpTo = -1
    }

    private func joinedText() -> String {
        sentences.sorted { $0.key < $1.key }.map(\.value).joined()
    }

    private func commitStableSentences() -> Bool {
        let upTo = stableUpTo
        guard upTo >= 0 else { return false }
        let doneKeys = sentences.keys.filter { $0 <= upTo }.sorted()
        let text = doneKeys.compactMap { sentences[$0] }.joined()
        doneKeys.forEach { sentences.removeValue(forKey: $0) }
        stableUpTo = -1
        committedChunkCeiling = max(committedChunkCeiling, upTo)
        AICallLog("[AICall] asr stable up to \(upTo), commit \"\(text)\" pending=\"\(joinedText())\"")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        submitUserText(text)
        return true
    }

    private func submitUserText(_ text: String) {
        setState(.thinking)
        transcript.append(AICallTranscriptEntry(isUser: true, text: text))
        let entryIndex = transcript.count - 1
        notifyTranscript(pendingUserText: joinedText())
        awaitingReply = true
        armReplyTimeout()
        sendToRobot(text, entryIndex: entryIndex)
    }

    private func sendToRobot(_ text: String, entryIndex: Int) {
        AICallLog("[AICall] sendToRobot \"\(text)\"")
        messageInputStore.sendMessage(payload: .text(TextSendMessagePayload(text: text)), option: nil) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, !self.released else { return }
                self.handleSendResult(result, entryIndex: entryIndex)
            }
        }
    }

    private func handleSendResult(_ result: Result<Void, ErrorInfo>, entryIndex: Int) {
        switch result {
        case .success:
            AICallLog("[AICall] sendToRobot success")
        case let .failure(error):
            AICallLog("[AICall] sendToRobot FAILED \(error)")
            markUserEntryFailed(entryIndex)
            delegate?.callController(self, didEncounterError: .sendFailed)
            guard state == .thinking else { return }
            cancelReplyTimeout()
            enterListening()
        }
    }

    private func sendVoiceSessionPing(_ action: String) {
        var option = SendMessageOption()
        option.onlineUserOnly = true
        messageInputStore.sendMessage(
            payload: .custom(CustomSendMessagePayload(
                customData: "{\"action\":\"\(action)\"}",
                description: RobotControlMessages.voiceSessionDescription
            )),
            option: option
        ) { result in
            switch result {
            case .success:
                AICallLog("[AICall] voicePing \(action) success")
            case let .failure(error):
                AICallLog("[AICall] voicePing \(action) FAILED \(error)")
            }
        }
    }

    fileprivate func handleAdvancedMessage(_ message: V2TIMMessage) {
        DispatchQueue.main.async { [weak self] in
            self?.handleStreamMessage(message)
        }
    }

    private func handleStreamMessage(_ message: V2TIMMessage) {
        guard !released, message.sender == robotUserID, let streamElem = message.streamElem,
              let msgID = message.msgID, !msgID.isEmpty else { return }
        guard !abandonedMsgIDs.contains(msgID) else { return }
        let timestamp = message.timestamp?.timeIntervalSince1970 ?? 0
        let inReplyState = state == .thinking || state == .speaking
        let isBoundReply = msgID == streamingMsgID && inReplyState
        let isAwaitedReply = msgID != streamingMsgID && state == .thinking && awaitingReply
        let isNewerReply = msgID != streamingMsgID && inReplyState && staleReplyPossible
            && boundReplyTimestamp >= 0 && timestamp > boundReplyTimestamp
        guard isBoundReply || isAwaitedReply || isNewerReply else {
            AICallLog("[AICall] drop stale stream \(msgID) in \(state)")
            if msgID != streamingMsgID {
                markReplyAbandoned(msgID)
            }
            return
        }
        if isNewerReply {
            preemptBoundReply(msgID)
        }
        if streamingMsgID != msgID {
            bindReply(msgID: msgID, timestamp: timestamp, keepTranscriptPosition: isNewerReply)
        }

        currentStreamEnded = streamElem.isStreamEnded
        updateAITranscript(streamElem.markdown ?? "", isStreaming: !currentStreamEnded)

        if !hasStartedTTS, !ttsStartPending, state == .thinking {
            startTTS(for: message)
        }

        if streamElem.isStreamEnded, !hasStartedTTS, !ttsStartPending, state == .thinking {
            AICallLog("[AICall] stream ended without TTS, fallback to text only")
            staleReplyPossible = false
            speechProgress?.removeLimit()
            enterListening()
        }
    }

    private func bindReply(msgID: String, timestamp: TimeInterval, keepTranscriptPosition: Bool) {
        AICallLog("[AICall] streamMsg \(streamingMsgID ?? "-") -> \(msgID)")
        streamingMsgID = msgID
        awaitingReply = false
        boundReplyTimestamp = timestamp
        if !keepTranscriptPosition {
            aiEntryIndex = -1
        }
        hasStartedTTS = false
        ttsStartPending = false
        ttsRequestActive = false
        lastTtsProgress = nil
        ttsGeneration += 1
        let generation = ttsGeneration
        speechProgress = config.syncTextWithSpeech
            ? AICallSpeechProgress(speed: config.ttsSpeed) { [weak self] in
                guard let self, self.ttsGeneration == generation,
                      self.lastTtsProgress?.messageID == msgID else { return 0 }
                return self.lastTtsProgress?.playedMilliseconds ?? 0
            } : nil
    }

    private func startTTS(for message: V2TIMMessage) {
        ttsStartPending = true
        ttsRequestActive = true
        let generation = ttsGeneration
        tts.playStreamMessage(message: message, speed: config.ttsSpeed, waitForStartAcknowledgement: false, onStart: { [weak self] in
            guard let self, !self.released, self.ttsGeneration == generation else { return }
            self.ttsStartPending = false
            self.hasStartedTTS = true
        }, onProgress: { [weak self] progress in
            guard let self, !self.released, self.ttsGeneration == generation else { return }
            self.handleTtsProgress(progress)
        }, onComplete: { [weak self] in
            guard let self, !self.released, self.ttsGeneration == generation else { return }
            self.handlePlaybackFinished()
        }, onError: { [weak self] code, desc in
            guard let self, !self.released, self.ttsGeneration == generation else { return }
            self.ttsStartPending = false
            self.ttsRequestActive = false
            if self.hasStartedTTS || self.state == .speaking || Self.ttsPlaybackErrorCodes.contains(code) {
                self.delegate?.callController(self, didEncounterError: .playbackUnavailable)
                guard !self.released, self.ttsGeneration == generation else { return }
                self.speechProgress?.removeLimit()
                self.enterListening()
            } else {
                AICallLog("[AICall] startTTS rejected (\(code) \(desc)), retry on next modify")
                if self.currentStreamEnded {
                    self.speechProgress?.removeLimit()
                    self.enterListening()
                }
            }
        })
    }

    private func preemptBoundReply(_ newMsgID: String) {
        AICallLog("[AICall] preempt reply \(streamingMsgID ?? "-") -> \(newMsgID)")
        if let current = streamingMsgID {
            markReplyAbandoned(current)
        }
        cancelSpeakingWatchdog()
        stopCurrentTTS()
        setState(.thinking)
        armReplyTimeout()
    }

    private func handleTtsProgress(_ progress: TtsPlaybackProgress) {
        guard progress.messageID == streamingMsgID else { return }
        let previous = lastTtsProgress
        lastTtsProgress = progress
        if progress.isSynthesisFinished {
            speechProgress?.markSynthesisFinished(totalMilliseconds: progress.synthesizedMilliseconds)
        }
        if state == .thinking {
            cancelReplyTimeout()
            setState(.speaking)
        }
        if state == .speaking, previous == nil || previous?.synthesizedMilliseconds != progress.synthesizedMilliseconds
            || previous?.playedMilliseconds != progress.playedMilliseconds
            || previous?.isSynthesisFinished != progress.isSynthesisFinished {
            armSpeakingWatchdog(pendingPlaybackMs: progress.isSynthesisFinished ? progress.synthesizedMilliseconds : 0)
        }
    }

    private func handlePlaybackFinished() {
        ttsRequestActive = false
        ttsStartPending = false
        guard !released, state == .speaking else { return }
        staleReplyPossible = false
        speechProgress?.removeLimit()
        enterListening()
    }

    private func updateAITranscript(_ markdown: String, isStreaming: Bool) {
        guard !markdown.isEmpty else { return }
        let entry = AICallTranscriptEntry(
            isUser: false,
            text: markdown,
            msgID: streamingMsgID,
            isStreaming: isStreaming,
            speechProgress: speechProgress
        )
        if aiEntryIndex >= 0, aiEntryIndex < transcript.count {
            transcript[aiEntryIndex] = entry
        } else {
            transcript.append(entry)
            aiEntryIndex = transcript.count - 1
        }
        notifyTranscript(pendingUserText: joinedText())
    }

    private func finalizeCurrentAIEntry() {
        let hadSpeechProgress = speechProgress != nil
        speechProgress?.settleAtCurrentPosition()
        speechProgress = nil
        guard transcript.indices.contains(aiEntryIndex) else { return }
        guard transcript[aiEntryIndex].isStreaming || hadSpeechProgress else { return }
        transcript[aiEntryIndex].isStreaming = false
        notifyTranscript(pendingUserText: joinedText())
    }

    private func bargeIn() {
        guard !released, state == .speaking else { return }
        enterListening(keepAsrText: true)
    }

    private func interruptThinking() {
        guard !released, state == .thinking else { return }
        enterListening(keepAsrText: true)
    }

    private func enterListening(keepAsrText: Bool = false) {
        guard !released else { return }
        abandonCurrentReply()
        guard !muted, !pausedExternally else {
            asr.implementation.cancel(stopCapture: false)
            awaitingAsrForListening = false
            clearSentences()
            notifyTranscript()
            setState(.idle)
            return
        }
        if !keepAsrText {
            clearSentences()
        }
        if asr.implementation.isLive {
            awaitingAsrForListening = false
            setState(.listening)
            notifyTranscript(pendingUserText: joinedText())
            _ = commitStableSentences()
            return
        }
        awaitingAsrForListening = true
        setState(.thinking)
        startNewASRSession()
    }

    private func abandonCurrentReply() {
        finalizeCurrentAIEntry()
        cancelReplyTimeout()
        cancelSpeakingWatchdog()
        if awaitingReply {
            staleReplyPossible = true
        }
        awaitingReply = false
        boundReplyTimestamp = -1
        if let current = streamingMsgID {
            markReplyAbandoned(current)
        }
        stopCurrentTTS()
    }

    private func markReplyAbandoned(_ msgID: String) {
        guard !abandonedMsgIDs.contains(msgID) else { return }
        abandonedMsgIDs.append(msgID)
        if abandonedMsgIDs.count > AICallConstants.maxAbandonedMessageIDs {
            abandonedMsgIDs.removeFirst(abandonedMsgIDs.count - AICallConstants.maxAbandonedMessageIDs)
        }
    }

    private func stopCurrentTTS() {
        speechProgress?.settleAtCurrentPosition()
        ttsGeneration += 1
        ttsRequestActive = false
        ttsStartPending = false
        lastTtsProgress = nil
        tts.stop(notifyCompletion: false)
    }

    private func markUserEntryFailed(_ index: Int) {
        guard transcript.indices.contains(index) else { return }
        transcript[index].isFailed = true
        notifyTranscript(pendingUserText: joinedText())
    }

    private func armReplyTimeout() {
        cancelReplyTimeout()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state == .thinking else { return }
            self.delegate?.callController(self, didEncounterError: .replyTimeout)
            self.enterListening()
        }
        replyTimeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(config.thinkingTimeoutMs), execute: work)
    }

    private func cancelReplyTimeout() {
        replyTimeoutWork?.cancel()
        replyTimeoutWork = nil
    }

    private func armSpeakingWatchdog(pendingPlaybackMs: Int = 0) {
        cancelSpeakingWatchdog()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.released, self.state == .speaking else { return }
            self.enterListening()
        }
        speakingWatchdogWork = work
        let timeoutMs = AICallConstants.speakingStallTimeoutMs + pendingPlaybackMs
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(timeoutMs), execute: work)
    }

    private func cancelSpeakingWatchdog() {
        speakingWatchdogWork?.cancel()
        speakingWatchdogWork = nil
    }

    private func currentLLMText() -> String {
        if transcript.indices.contains(aiEntryIndex) {
            return transcript[aiEntryIndex].text
        }
        return transcript.last { !$0.isUser }?.text ?? ""
    }

    private func setState(_ newState: AICallState) {
        guard state != newState else { return }
        AICallLog("[AICall] state \(state) -> \(newState)")
        state = newState
        delegate?.callController(self, didChangeState: newState)
    }

    private func notifyTranscript(pendingUserText: String = "") {
        let entries = pendingUserText.isEmpty
            ? transcript
            : transcript + [AICallTranscriptEntry(isUser: true, text: pendingUserText)]
        delegate?.callController(self, didChangeTranscript: entries)
    }
}

extension AICallController: RealtimeASRListener {
    func onReceiveTranscriberPCM(_ pcm: [Int16]) {
        onAudioFrame(pcm)
    }

    func onReceiveTranscriberMessage(_ message: ChatRealtimeASRMessage) {
        handleASRMessage(message)
    }

    func onRealtimeTranscriberStarted(_ voiceId: String) {
        guard !released else { return }
        startFailed = false
        guard awaitingAsrForListening else { return }
        awaitingAsrForListening = false
        if state == .speaking || ttsRequestActive {
            if state == .thinking {
                armReplyTimeout()
            }
            return
        }
        setState(.listening)
    }

    func onRealtimeTranscriberError(_ errorCode: Int32, errorMsg: String) {
        guard !released else { return }
        if asr.implementation.lastErrorWasCapture {
            awaitingAsrForListening = false
            startFailed = true
            delegate?.callController(self, didEncounterError: .audioUnavailable)
            delegate?.callControllerDidFailListening(self)
            setState(.idle)
        } else if !asr.implementation.isLive {
            awaitingAsrForListening = false
            startFailed = true
            if errorCode == AICallConstants.asrServiceUnavailableCode {
                asr.implementation.cancel(stopCapture: true)
                delegate?.callController(self, didEncounterError: .asrServiceUnavailable)
            } else {
                delegate?.callController(self, didEncounterError: .asrStartFailed)
                delegate?.callControllerDidFailListening(self)
            }
            setState(.idle)
        } else {
            AICallLog("[AICall] ASR error code=\(errorCode) desc=\(errorMsg)")
        }
    }

    func onVoiceprintEnrolled() {
        guard !released else { return }
        delegate?.callControllerDidEnrollVoiceprint(self)
    }
}

private final class AICallAdvancedMsgListener: NSObject, V2TIMAdvancedMsgListener {
    weak var controller: AICallController?

    init(controller: AICallController) {
        self.controller = controller
    }

    func onRecvNewMessage(msg: V2TIMMessage) {
        controller?.handleAdvancedMessage(msg)
    }

    func onRecvMessageModified(msg: V2TIMMessage) {
        controller?.handleAdvancedMessage(msg)
    }
}
