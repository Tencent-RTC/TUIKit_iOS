import AtomicXCore
import AVFoundation
import Combine
import UIKit

final class CallLauncher {

    static let shared = CallLauncher()

    private let callWindow = CallWindow()
    private let pictureInPicture = PictureInPictureFeature()
    private var cancellables = Set<AnyCancellable>()
    private var isHangingUp = false
    private var isAnswering = false
    private var preparedCallId = ""
    private var joiningCallId = ""
    private var beautyInitializedCallId = ""
    private var expandedIncomingCallId = ""
    private var minimizedCallId = ""
    private(set) var isBlurEnabled = false
    private var didRequestBlurChange = false
    private var didOpenCamera = false
    private var transcriber: AITranscriberStore?
    private var runningCallId = ""
    private var appliedLanguage: SourceLanguage?
    private var transcriptionGeneration = 0
    private var isTranscriptionBusy = false
    private var didRetryStopTranscription = false
    private var lastTranscriptionRequestTime: TimeInterval = 0
    private static let transcriptionRequestInterval: TimeInterval = 0.5
    private var incomingPermissionCallId = ""
    private var incomingPermissionInFlight = false
    private var permissionGeneration = 0

    private var sourceLanguage: SourceLanguage {
        switch CallKitConfig.shared.transcriptionTargetLanguage {
        case "zh": return .chinese
        case "en": return .english
        case "ko": return .korean
        case "ja": return .japanese
        default: return .chineseEnglish
        }
    }

    private init() {
        subscribeCallState()
        subscribeCallEvents()
        subscribeDeviceErrors()
        setupTranscriptionObserver()
    }

    func join(callId: String, completion: CompletionClosure?) {
        joiningCallId = callId
        CallStore.shared.join(callId: callId) { result in
            if case .failure = result, self.joiningCallId == callId {
                self.joiningCallId = ""
            }
            completion?(result)
        }
    }

    func hangup() {
        let callId = CallStore.shared.state.value.activeCall.callId
        guard !isHangingUp, !callId.isEmpty else { return }
        isHangingUp = true
        CallStore.shared.hangup { result in
            if case .failure(let error) = result {
                CallKitLog.error("hangup failed: code=\(error.code) message=\(error.message)")
            }
            DispatchQueue.main.async { self.isHangingUp = false }
        }
    }

    func acceptIncoming() {
        let state = CallStore.shared.state.value
        let call = state.activeCall
        let selfID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        let isIncomingWaiting = !call.callId.isEmpty && state.selfInfo.status == .waiting
            && !call.inviterId.isEmpty && call.inviterId != selfID
        guard isIncomingWaiting else {
            respondIncoming(accept: true)
            return
        }
        guard !incomingPermissionInFlight else { return }
        incomingPermissionCallId = call.callId
        incomingPermissionInFlight = true
        let generation = permissionGeneration
        CallKitPermission.shared.ensure(mediaType: call.mediaType, session: "incoming-\(call.callId)") { [weak self] granted in
            guard let self else { return }
            self.incomingPermissionInFlight = false
            let current = CallStore.shared.state.value.activeCall
            guard generation == self.permissionGeneration, current.callId == call.callId else { return }
            self.respondIncoming(accept: granted)
        }
    }

    func rejectIncoming() {
        respondIncoming(accept: false)
    }

    func minimize() {
        let callId = CallStore.shared.state.value.activeCall.callId
        guard CallKitConfig.shared.enableFloatWindow, !callId.isEmpty,
              callWindow.isShowing, !callWindow.isFloating else { return }
        minimizedCallId = callId
        if callWindow.handOverCameraPreview() {
            didOpenCamera = true
        }
        callWindow.showFloating { [weak self] in self?.restoreFromFloating() }
    }

    func setFloatWindowEnabled(_ enable: Bool) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.setFloatWindowEnabled(enable) }
            return
        }
        CallKitConfig.shared.enableFloatWindow = enable
        pictureInPicture.setEnabled(enable)
    }

    func setBlurEnabled(_ enable: Bool) {
        isBlurEnabled = enable
        didRequestBlurChange = true
        sendBlurLevel(enable ? 2 : 0)
    }

    private func resetBlurIfNeeded() {
        guard didRequestBlurChange else { return }
        didRequestBlurChange = false
        isBlurEnabled = false
        sendBlurLevel(0)
    }

    private func sendBlurLevel(_ level: Int) {
        CallStore.shared.callExperimentalAPI(jsonStr: "{\"api\":\"setBlurBackground\",\"params\":{\"level\":\(level)}}")
    }

    private func restoreFromFloating() {
        guard callWindow.isFloating else { return }
        minimizedCallId = ""
        guard !CallStore.shared.state.value.activeCall.callId.isEmpty else {
            dismissAllCallUI()
            return
        }
        callWindow.showFullScreen(CallViewController(restoredFromFloating: true))
    }

    private func respondIncoming(accept: Bool) {
        guard !isAnswering else { return }
        isAnswering = true
        let done: (Result<Void, ErrorInfo>) -> Void = { result in
            if case .failure(let error) = result {
                CallKitLog.error("respondIncoming(accept: \(accept)) failed: code=\(error.code) message=\(error.message)")
            }
            DispatchQueue.main.async { self.isAnswering = false }
        }
        accept ? CallStore.shared.accept(completion: done) : CallStore.shared.reject(completion: done)
    }

    private func subscribeCallState() {
        CallStore.shared.state
            .subscribe(StatePublisherSelector { state in
                let call = state.activeCall
                return "\(call.callId)|\(state.selfInfo.status.rawValue)|\(call.mediaType?.rawValue ?? 0)|\(call.inviterId)|\(state.isMultiCall)"
            })
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.routeToCurrentState()
            }
            .store(in: &cancellables)
    }

    private func subscribeCallEvents() {
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.restoreIncomingUIIfNeeded() }
            .store(in: &cancellables)
        CallStore.shared.callEventPublisher
            .receive(on: RunLoop.main)
            .sink { [weak self] event in
                if case .onCallEnded(_, _, let reason, let userId) = event {
                    self?.handleCallEnded(reason: reason, endedBy: userId)
                }
            }
            .store(in: &cancellables)
    }

    private func subscribeDeviceErrors() {
        DeviceStore.shared.state
            .subscribe(StatePublisherSelector { $0.microphoneLastError })
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { error in
                guard error == .occupiedError else { return }
                DeviceStore.shared.closeLocalMicrophone()
            }
            .store(in: &cancellables)
    }

    private func setupTranscriptionObserver() {
        let callChanged = CallStore.shared.state
            .subscribe(StatePublisherSelector { "\($0.selfInfo.status.rawValue)|\($0.activeCall.callId)" })
            .removeDuplicates()
            .map { _ in }
        Publishers.Merge(CallKitConfig.shared.transcriptionChanged, callChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.applyTranscriptionState() }
            .store(in: &cancellables)
    }

    private func applyTranscriptionState() {
        let state = CallStore.shared.state.value
        let callId = state.activeCall.callId
        if transcriber != nil, runningCallId != callId {
            releaseTranscriber()
        }
        guard !isTranscriptionBusy else { return }
        let shouldRun = CallKitConfig.shared.enableAITranscriber && !callId.isEmpty && state.selfInfo.status == .accept
        if !shouldRun {
            if transcriber != nil { stopTranscriber() }
            return
        }
        didRetryStopTranscription = false
        if transcriber == nil {
            startTranscriber(callId: callId)
        } else if appliedLanguage != sourceLanguage {
            updateTranscriberLanguage()
        }
    }

    private func sendTranscriptionRequest(_ send: @escaping (AITranscriberStore, @escaping CompletionClosure) -> Void,
                                          onResult: @escaping (ErrorInfo?) -> Void) {
        guard let store = transcriber else { return }
        isTranscriptionBusy = true
        let generation = transcriptionGeneration
        let now = ProcessInfo.processInfo.systemUptime
        let wait = max(0, lastTranscriptionRequestTime + Self.transcriptionRequestInterval - now)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, generation == self.transcriptionGeneration else { return }
            self.lastTranscriptionRequestTime = ProcessInfo.processInfo.systemUptime
            send(store) { result in
                DispatchQueue.main.async {
                    guard generation == self.transcriptionGeneration else { return }
                    self.isTranscriptionBusy = false
                    if case .failure(let error) = result {
                        onResult(error)
                    } else {
                        onResult(nil)
                    }
                    self.applyTranscriptionState()
                }
            }
        }
    }

    private func startTranscriber(callId: String) {
        let language = sourceLanguage
        transcriber = AITranscriberStore.create(roomID: callId)
        runningCallId = callId
        appliedLanguage = language
        sendTranscriptionRequest({ store, done in
            store.startTranscription(myLanguage: language, config: TranscriptionConfig(enableTranslation: true),
                                     completion: done)
        }, onResult: { [weak self] error in
            guard let self, let error else { return }
            CallKitLog.error("startTranscription failed: code=\(error.code) message=\(error.message)")
            self.transcriber = nil
            self.runningCallId = ""
            self.appliedLanguage = nil
            guard CallKitConfig.shared.enableAITranscriber else { return }
            CallKitToast.show(CallKitResources.text("callkit.cc.start_failed"))
            CallKitConfig.shared.updateCurrentCallAITranscriber(false)
        })
    }

    private func updateTranscriberLanguage() {
        let language = sourceLanguage
        appliedLanguage = language
        sendTranscriptionRequest({ store, done in
            store.updateTranscription(myLanguage: language, config: TranscriptionConfig(enableTranslation: true),
                                      completion: done)
        }, onResult: { error in
            guard let error else { return }
            CallKitLog.error("updateTranscription failed: code=\(error.code) message=\(error.message)")
        })
    }

    private func stopTranscriber() {
        sendTranscriptionRequest({ store, done in
            store.stopTranscription(completion: done)
        }, onResult: { [weak self] error in
            guard let self else { return }
            if let error {
                CallKitLog.warning("stopTranscription failed: code=\(error.code) message=\(error.message)")
                if !self.didRetryStopTranscription {
                    self.didRetryStopTranscription = true
                    return
                }
            }
            self.didRetryStopTranscription = false
            self.transcriber = nil
            self.runningCallId = ""
            self.appliedLanguage = nil
        })
    }

    private func releaseTranscriber() {
        transcriptionGeneration += 1
        isTranscriptionBusy = false
        didRetryStopTranscription = false
        transcriber?.stopTranscription { result in
            guard case .failure(let error) = result else { return }
            CallKitLog.warning("stopTranscription failed: code=\(error.code) message=\(error.message)")
        }
        transcriber = nil
        runningCallId = ""
        appliedLanguage = nil
    }

    private func restoreIncomingUIIfNeeded() {
        let state = CallStore.shared.state.value
        let call = state.activeCall
        let selfID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        guard !call.callId.isEmpty, state.selfInfo.status == .waiting,
              !call.inviterId.isEmpty, call.inviterId != selfID else { return }
        routeToCurrentState()
    }

    private func routeToCurrentState() {
        let state = CallStore.shared.state.value
        let call = state.activeCall
        let selfID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        let isOutgoing = !call.inviterId.isEmpty && call.inviterId == selfID
        let status = state.selfInfo.status

        guard !call.callId.isEmpty else {
            dismissAllCallUI()
            return
        }
        if call.callId == joiningCallId && !joiningCallId.isEmpty && status == .waiting {
            return
        }

        if !minimizedCallId.isEmpty, minimizedCallId != call.callId {
            minimizedCallId = ""
            callWindow.dismiss()
        }
        callWindow.refreshFloatingLayout()

        switch status {
        case .waiting where isOutgoing:
            prepareAudioSession(callId: call.callId, mediaType: call.mediaType)
            showCallViewIfNeeded()
            Ringtone.shared.startDialTone()
        case .waiting:
            let wantsBanner = CallKitConfig.shared.enableIncomingBanner
                && expandedIncomingCallId != call.callId
                && !callWindow.isShowing
            if wantsBanner {
                showIncomingBanner()
            } else {
                showCallViewIfNeeded()
            }
            Ringtone.shared.startRinging()
        case .accept:
            joiningCallId = ""
            callWindow.dismissBanner()
            prepareAudioSession(callId: call.callId, mediaType: call.mediaType)
            showCallViewIfNeeded()
            Ringtone.shared.stopAll()
        default:
            break
        }
    }

    private func showIncomingBanner() {
        guard !callWindow.isBannerShowing else { return }
        let mediaType = CallStore.shared.state.value.activeCall.mediaType
        let banner = IncomingBannerView(mediaType: mediaType)
        banner.reload()
        banner.onAccept = { self.acceptIncoming() }
        banner.onReject = { self.rejectIncoming() }
        banner.onExpand = {
            self.expandedIncomingCallId = CallStore.shared.state.value.activeCall.callId
            self.callWindow.dismissBanner()
            self.showCallViewIfNeeded()
        }
        callWindow.showBanner(banner)
    }

    private func showCallViewIfNeeded() {
        guard !callWindow.isShowing else { return }
        callWindow.showFullScreen(CallViewController())
    }

    private func dismissAllCallUI() {
        permissionGeneration += 1
        if !incomingPermissionCallId.isEmpty {
            CallKitPermission.shared.reset(session: "incoming-\(incomingPermissionCallId)")
        }
        incomingPermissionCallId = ""
        incomingPermissionInFlight = false
        Ringtone.shared.stopAll()
        callWindow.dismissBanner()
        callWindow.dismiss()
        resetBlurIfNeeded()
        CallKitConfig.shared.resetCurrentCallAITranscriber()
        teardownAudioSession()
        expandedIncomingCallId = ""
        minimizedCallId = ""
    }

    private func handleCallEnded(reason: CallEndReason, endedBy userId: String) {
        joiningCallId = ""
        let call = CallStore.shared.state.value.activeCall
        let isMulti = !call.chatGroupId.isEmpty || call.inviteeIds.count > 1
        dismissAllCallUI()
        let selfID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        guard !selfID.isEmpty, userId != selfID, !isMulti || reason == .endByServer else { return }
        let key: String
        switch reason {
        case .hangup, .unknown, .offline, .endByServer: key = "callkit.call.call_ended"
        case .reject: key = "callkit.call.peer_rejected"
        case .noResponse: key = "callkit.call.peer_no_answer"
        case .lineBusy: key = "callkit.call.peer_busy"
        case .canceled: key = "callkit.call.peer_canceled"
        default: return
        }
        CallKitToast.show(CallKitResources.text(key))
    }

    func prepareVideoBeautyIfNeeded() {
        let call = CallStore.shared.state.value.activeCall
        guard call.mediaType == .video, !call.callId.isEmpty, beautyInitializedCallId != call.callId else { return }
        beautyInitializedCallId = call.callId
        BaseBeautyStore.shared.setSmoothLevel(smoothLevel: 2)
    }

    private func prepareAudioSession(callId: String, mediaType: CallMediaType?) {
        guard preparedCallId != callId else { return }
        preparedCallId = callId
        let isVideo = mediaType == .video
        requestMicrophonePermission { granted in
            guard granted else { return CallKitLog.warning("microphone permission denied") }
            DeviceStore.shared.openLocalMicrophone { result in
                guard case .failure(let error) = result else { return }
                CallKitLog.error("openLocalMicrophone failed: code=\(error.code) message=\(error.message)")
            }
        }
        if isVideo {
            requestCameraPermission { granted in
                guard granted else { return CallKitLog.warning("camera permission denied") }
                self.prepareVideoBeautyIfNeeded()
                self.didOpenCamera = true
                DeviceStore.shared.openLocalCamera(isFront: true) { result in
                    guard case .failure(let error) = result else { return }
                    CallKitLog.error("openLocalCamera failed: code=\(error.code) message=\(error.message)")
                }
            }
        }
        setAudioRoute(earpiece: !isVideo)
    }

    private func teardownAudioSession() {
        preparedCallId = ""
        beautyInitializedCallId = ""
        if didOpenCamera {
            didOpenCamera = false
            DeviceStore.shared.closeLocalCamera()
        }
        DeviceStore.shared.closeLocalMicrophone()
        setAudioRoute(earpiece: false)
    }

    private func setAudioRoute(earpiece: Bool) {
        let speakers = DeviceStore.shared.state.value.speakerList
        let targetName = earpiece ? "earpiece" : "speakerphone"
        guard let device = speakers.first(where: { $0.deviceName == targetName }) else { return }
        DeviceStore.shared.setCurrentSpeaker(device)
    }

    private func requestMicrophonePermission(completion: @escaping (Bool) -> Void) {
        let reply: (Bool) -> Void = { granted in DispatchQueue.main.async { completion(granted) } }
        if #available(iOS 17.0, *) {
            AVAudioApplication.requestRecordPermission(completionHandler: reply)
        } else {
            AVAudioSession.sharedInstance().requestRecordPermission(reply)
        }
    }

    private func requestCameraPermission(completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }
}
