import SnapKit
import UIKit

/// 试听目标只影响本机临时变声，不写入已使用的音色。
enum VoiceTalkTarget {
    case ai(AIVoice)
    case basic(CGPoint)
}

/// 手指按住时显示实时波形，松开后补录尾音并自动回放，播完即退出试听。
final class VoiceTalkPreviewView: UIView {
    private enum State { case idle, preparing, recording, finishing, playing }

    private static let tailMs = 600
    private static let minDurationMs = 500
    private static let preparationTimeout: TimeInterval = 3
    private static let uplinkDrainMs = 300

    private let recorder = VoiceLoungeTalkRecorder()
    private let waveCard = UIView()
    private let waveView = VoiceTalkWaveView()
    private let countdownLabel = LiveText.voiceLounge(.itemTitle, tone: .primary, alignment: .center)
    private let hintLabel = LiveText.voiceLounge(.itemTitle, tone: .primary, alignment: .center, emphasized: true)
    private let arc = CAGradientLayer()
    private let arcMask = CAShapeLayer()
    private var state = State.idle
    private var holdGeneration = UUID()
    private var phaseTimeout: DispatchWorkItem?
    private var recordingStartedMs = 0

    private var uptimeMs: Int { Int(DispatchTime.now().uptimeNanoseconds / 1_000_000) }
    private var needsVoiceRestore = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        backgroundColor = UIColor.black.withAlphaComponent(0.82)
        arc.startPoint = CGPoint(x: 0.5, y: 0)
        arc.endPoint = CGPoint(x: 0.5, y: 1)
        arc.locations = [0, 0.49, 0.75]
        arc.mask = arcMask
        layer.addSublayer(arc)
        waveCard.backgroundColor = UIColor(red: 25.0 / 255, green: 22.0 / 255, blue: 34.0 / 255, alpha: 1)
        waveCard.layer.cornerRadius = 18
        waveCard.layer.borderWidth = 1
        waveCard.layer.borderColor = UIColor(white: 1, alpha: 0.1).cgColor
        addSubview(waveCard)
        waveCard.addSubview(waveView)
        waveCard.addSubview(countdownLabel)
        addSubview(hintLabel)
        waveCard.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.equalToSuperview().multipliedBy(0.56)
            make.height.equalTo(68)
        }
        waveView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(20)
            make.top.equalToSuperview().offset(10)
            make.height.equalTo(32)
        }
        countdownLabel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalTo(waveView.snp.bottom).offset(2)
        }
        hintLabel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(20)
            make.bottom.equalToSuperview().inset(VoiceChangerStyle.footerBottomGap)
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(cancelPreview)))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { close(immediate: true) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let height = min(bounds.height, 138)
        let width = bounds.width
        let shoulder = height * 0.27
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: shoulder))
        path.addCurve(
            to: CGPoint(x: width / 2, y: 0), controlPoint1: CGPoint(x: width * 0.03, y: shoulder * 0.42),
            controlPoint2: CGPoint(x: width * 0.24, y: 0))
        path.addCurve(
            to: CGPoint(x: width, y: shoulder), controlPoint1: CGPoint(x: width * 0.76, y: 0),
            controlPoint2: CGPoint(x: width * 0.97, y: shoulder * 0.42))
        path.addLine(to: CGPoint(x: width, y: height))
        path.addLine(to: CGPoint(x: 0, y: height))
        path.close()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.frame = CGRect(x: 0, y: bounds.height - height, width: width, height: height)
        arcMask.frame = arc.bounds
        arcMask.path = path.cgPath
        CATransaction.commit()
    }

    func begin(_ target: VoiceTalkTarget) {
        guard window != nil, UIApplication.shared.applicationState == .active, state == .idle else { return }
        let generation = UUID()
        holdGeneration = generation
        state = .preparing
        VoiceChangerPreviewClip.shared.stop()
        guard recorder.silenceUplink() else {
            close()
            LiveToast.show(LiveKitResources.localizedString("tuilivekit.voiceroom.voice.apply_failed"))
            return
        }
        VoiceChangerPreviewClip.shared.finishCaptureProtection()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.isPreparing(generation) else { return }
            self.close()
        }
        phaseTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.preparationTimeout, execute: timeout)
        isHidden = false
        waveView.startLive()
        renderHint(isRecording: true)
        engage(target, generation: generation)
    }

    private func renderHint(isRecording: Bool) {
        let key =
            isRecording ? "tuilivekit.voiceroom.voice.release_to_preview" : "tuilivekit.voiceroom.voice.previewing"
        hintLabel.text = LiveKitResources.localizedString(key)
        let colors: [UInt32] = isRecording ? [0x635F78, 0x332F48, 0x2A273E] : [0x2B263B, 0x1D1A29, 0x191724]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.colors = colors.map { color in
            UIColor(
                red: CGFloat(color >> 16) / 255, green: CGFloat((color >> 8) & 0xFF) / 255,
                blue: CGFloat(color & 0xFF) / 255, alpha: 1
            ).cgColor
        }
        CATransaction.commit()
    }

    private func isPreparing(_ generation: UUID) -> Bool { state == .preparing && holdGeneration == generation }

    private func engage(_ target: VoiceTalkTarget, generation: UUID) {
        // 已安装可写保护，收到的每一帧都会清零。取消时先还原声音。
        needsVoiceRestore = true
        let tuner = VoiceLoungeVoiceTuner.shared
        switch target {
        case .ai(let voice):
            tuner.clearCustom()
            VoiceChangerAIEngine.apply(
                roleID: voice.id, canApply: { [weak self] in self?.isPreparing(generation) == true },
                onFailure: { [weak self] in
                    guard let self, self.isPreparing(generation) else { return }
                    self.close()
                },
                onApplied: { [weak self] in
                    guard let self, self.isPreparing(generation) else { return }
                    self.startRecording(generation: generation)
                })
        case .basic(let point):
            VoiceChangerAIEngine.reset()
            tuner.applyCustom(point)
            startRecording(generation: generation)
        }
    }

    private func startRecording(generation: UUID) {
        phaseTimeout?.cancel()
        state = .recording
        recordingStartedMs = uptimeMs
        recorder.start(
            onLevel: { [weak self] level in
                guard let self, self.holdGeneration == generation, self.state == .recording else { return }
                self.waveView.pushLevel(level)
            },
            onReachLimit: { [weak self] in
                guard let self, self.holdGeneration == generation else { return }
                self.end()
            })
        updateRecordingCountdown(generation: generation)
    }

    private func updateRecordingCountdown(generation: UUID) {
        guard holdGeneration == generation, state == .recording else { return }
        let duration = VoiceLoungeTalkRecorder.maxDurationMs
        let elapsed = uptimeMs - recordingStartedMs
        showCountdown(voiceTalkRemainingSeconds(durationMs: duration, elapsedMs: elapsed))
        guard elapsed < duration else {
            end()
            return
        }
        let tick = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.updateRecordingCountdown(generation: generation)
        }
        phaseTimeout = tick
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(1000 - elapsed % 1000), execute: tick)
    }

    private func showCountdown(_ seconds: Int) { countdownLabel.text = String(format: "00:%02d", seconds) }

    func end() {
        if state == .preparing {
            close()
            return
        }
        guard state == .recording else { return }
        phaseTimeout?.cancel()
        phaseTimeout = nil
        let generation = holdGeneration
        let heldDuration = recorder.durationMs()
        state = .finishing
        countdownLabel.text = nil
        renderHint(isRecording: false)
        let tail = heldDuration >= VoiceLoungeTalkRecorder.maxDurationMs ? 0 : Self.tailMs
        recorder.finishRecording(tailMs: tail) { [weak self] duration in
            guard let self, self.holdGeneration == generation, self.state == .finishing else { return }
            guard heldDuration >= Self.minDurationMs else {
                self.close()
                LiveToast.show("说话时间太短")
                return
            }
            self.play(duration: duration, generation: generation)
        }
    }

    private func play(duration: Int, generation: UUID) {
        state = .playing
        waveView.showStatic(recorder.recordedLevels())
        showCountdown(voiceTalkRemainingSeconds(durationMs: duration, elapsedMs: 0))
        let started = recorder.play(
            durationMs: duration,
            onProgress: { [weak self] progress, elapsed in
                guard let self, self.holdGeneration == generation, self.state == .playing else { return }
                self.waveView.progress = progress
                self.showCountdown(voiceTalkRemainingSeconds(durationMs: duration, elapsedMs: elapsed))
            },
            onFinish: { [weak self] in
                guard let self, self.holdGeneration == generation, self.state == .playing else { return }
                self.close()
            })
        if !started { close() }
    }

    /// 关闭、切页、下麦或退后台统一取消试听。旧回调不得关闭下一次试听。
    func close(immediate: Bool = false) {
        guard state != .idle else {
            if immediate { recorder.release() }
            return
        }
        state = .idle
        holdGeneration = UUID()
        phaseTimeout?.cancel()
        phaseTimeout = nil
        recorder.stopPlayback()
        let restore = needsVoiceRestore
        needsVoiceRestore = false
        if restore { restoreAppliedVoice() }
        recorder.release(after: restore && !immediate ? Self.uplinkDrainMs : 0)
        waveView.stopLive()
        countdownLabel.text = nil
        isHidden = true
    }

    private func restoreAppliedVoice() {
        let store = VoiceChangerStore.shared
        let tuner = VoiceLoungeVoiceTuner.shared
        VoiceChangerAIEngine.reset()
        switch store.applied {
        case .ai(let voice):
            tuner.clearCustom()
            let generation = holdGeneration
            let roomGeneration = store.roomGeneration
            let isCardVoice = store.isCardVoice
            let canRestore = { [weak self] in
                self?.holdGeneration == generation && store.roomGeneration == roomGeneration
                    && store.applied == .ai(voice) && store.isCardVoice == isCardVoice
            }
            VoiceChangerAIEngine.apply(
                roleID: voice.id, forCard: isCardVoice, canApply: canRestore,
                onFailure: {
                    // 魔音卡仍须保留卡面与队列，仅普通 AI 恢复失败时回落到原声。
                    guard !isCardVoice, canRestore() else { return }
                    store.restoreOriginal()
                })
        case .basicPreset(let preset): tuner.applyCustom(preset.point)
        case .custom(let saved): tuner.applyCustom(CGPoint(x: saved.pitch, y: saved.thickness))
        case .original: tuner.clearCustom()
        }
    }

    @objc private func cancelPreview() { close() }
}

private func voiceTalkRemainingSeconds(durationMs: Int, elapsedMs: Int) -> Int {
    (max(0, durationMs - max(0, elapsedMs)) + 999) / 1000
}

/// 录音中显示实时波形；回放时按录制音量绘制，并从左至右高亮播放进度。
final class VoiceTalkWaveView: UIView {
    var progress: CGFloat = 0 { didSet { setNeedsDisplay() } }

    private static let barWidth: CGFloat = 2.5
    private static let barGap: CGFloat = 2
    private static let minBar: CGFloat = 3
    private static let liveBaseline: CGFloat = 0.15
    private let inactiveColor = UIColor.white.withAlphaComponent(0.45)
    private var live = false
    private var level: CGFloat = 0
    private var shownLevel: CGFloat = 0
    private var staticLevels: [Float] = []
    private var link: CADisplayLink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isUserInteractionEnabled = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopLink() } else if live { startLink() }
    }

    func startLive() {
        live = true
        level = 0
        shownLevel = 0
        progress = 0
        startLink()
    }

    func stopLive() {
        live = false
        stopLink()
        staticLevels.removeAll()
    }

    func pushLevel(_ value: Float) { level = CGFloat(min(1, max(0, value))) }

    func showStatic(_ levels: [Float]) {
        stopLive()
        staticLevels = levels
        progress = 0
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let width = bounds.width
        let height = bounds.height
        let count = max(1, Int((width + Self.barGap) / (Self.barWidth + Self.barGap)))
        let used = CGFloat(count) * Self.barWidth + CGFloat(count - 1) * Self.barGap
        var x = (width - used) / 2
        let centerY = height / 2
        if live {
            shownLevel += (level - shownLevel) * 0.35
            let time = CGFloat(CACurrentMediaTime())
            for i in 0..<count {
                let position = count == 1 ? 0.5 : CGFloat(i) / CGFloat(count - 1)
                let envelope = sin(position * .pi)
                let wobble = 0.55 + 0.45 * sin(time * 9 + CGFloat(i) * 0.9)
                let amp = (Self.liveBaseline + (1 - Self.liveBaseline) * shownLevel) * envelope * wobble
                drawBar(
                    context, x: x, centerY: centerY, height: Self.minBar + (height - Self.minBar) * amp, color: .white)
                x += Self.barWidth + Self.barGap
            }
            return
        }
        for i in 0..<count {
            let value = sample(i, count)
            let played = (CGFloat(i) + 0.5) / CGFloat(count) <= progress
            drawBar(
                context, x: x, centerY: centerY, height: Self.minBar + (height - Self.minBar) * value,
                color: played ? .white : inactiveColor)
            x += Self.barWidth + Self.barGap
        }
    }

    private func sample(_ i: Int, _ count: Int) -> CGFloat {
        guard !staticLevels.isEmpty else { return 0 }
        let from = i * staticLevels.count / count
        let to = max(from + 1, (i + 1) * staticLevels.count / count)
        var peak: Float = 0
        for k in from..<min(to, staticLevels.count) { peak = max(peak, staticLevels[k]) }
        return CGFloat(peak)
    }

    private func drawBar(_ context: CGContext, x: CGFloat, centerY: CGFloat, height: CGFloat, color: UIColor) {
        let rect = CGRect(x: x, y: centerY - height / 2, width: Self.barWidth, height: height)
        context.setFillColor(color.cgColor)
        context.addPath(UIBezierPath(roundedRect: rect, cornerRadius: Self.barWidth / 2).cgPath)
        context.fillPath()
    }

    private func startLink() {
        guard link == nil, window != nil else { return }
        let displayLink = CADisplayLink(
            target: WeakDisplayLinkProxy(self), selector: #selector(WeakDisplayLinkProxy.step))
        displayLink.add(to: .main, forMode: .common)
        link = displayLink
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }
}

/// CADisplayLink 强引用 target；弱代理避免波形视图被保留。
private final class WeakDisplayLinkProxy: NSObject {
    private weak var view: VoiceTalkWaveView?

    init(_ view: VoiceTalkWaveView) { self.view = view }

    @objc func step() { view?.setNeedsDisplay() }
}
