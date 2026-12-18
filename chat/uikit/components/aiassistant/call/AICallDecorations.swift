import SnapKit
import UIKit

internal final class AICallDecorations: NSObject {
    private enum Layout {
        static let hintInterval: TimeInterval = 3.2
        static let timerInterval: TimeInterval = 1
        static let debugInterval: TimeInterval = 0.2
        static let hintFont: CGFloat = 13
        static let labelFont: CGFloat = 12
        static let columnWidth: CGFloat = 72
        static let labelGap: CGFloat = 8
        static let hintGap: CGFloat = 6
        static let hintBottom: CGFloat = 26
        static let horizontalInset: CGFloat = 32
        static let buttonSize: CGFloat = 56
        static let disclaimerGap: CGFloat = 12
        static let debugBottom: CGFloat = 168
        static let maximumLogLines = 120
        static let fadeOut: TimeInterval = 0.2
        static let fadeIn: TimeInterval = 0.24
        static let pillPadding: CGFloat = 28
    }
    internal static let logNotification = Notification.Name("TUIChatKitAICallDebugLine")
    private let options: AICallUiOptions
    private weak var root: UIView?
    private weak var pill: UILabel?
    private let hintLabel = UILabel()
    private let micLabel = UILabel()
    private let debugText = UITextView()
    private let debugButton = UIButton(type: .system)
    private var hintIndex = 0
    private var hintTimer: Timer?
    private var callTimer: Timer?
    private var debugTimer: Timer?
    private var startedAt: TimeInterval?
    private var logs: [String] = []
    private var userSpoke = false
    private var hintAllowed = true
    private let snapshot: () -> String

    internal init(options: AICallUiOptions, root: UIView, topBar: UIView, pill: UILabel,
                  status: UILabel, buttons: UIStackView, disclaimer: UILabel, snapshot: @escaping () -> String) {
        self.options = options
        self.root = root
        self.pill = pill
        self.snapshot = snapshot
        super.init()
        if options.auroraStyle {
            let background = AICallGradientBackground()
            root.insertSubview(background, at: 0)
            background.snp.makeConstraints { $0.edges.equalToSuperview() }
        }
        if options.showButtonLabels { installLabels(root: root, buttons: buttons, disclaimer: disclaimer) }
        if !options.sampleHints.isEmpty { installHints(root: root, status: status, buttons: buttons) }
        if options.showCallTimer { pill.text = LocalizedChatString("AICallConnecting") }
        #if DEBUG
        installDebug(root: root, topBar: topBar)
        NotificationCenter.default.addObserver(self, selector: #selector(appendLog(_:)), name: Self.logNotification, object: nil)
        #endif
    }

    deinit { stop() }

    private func installLabels(root: UIView, buttons: UIStackView, disclaimer: UILabel) {
        let row = UIStackView()
        row.axis = .horizontal
        for key in ["AICallLabelMute", "AICallLabelSubtitle", "AICallHangup"] {
            let label = key == "AICallLabelMute" ? micLabel : UILabel()
            label.text = LocalizedChatString(key)
            label.font = .systemFont(ofSize: Layout.labelFont)
            label.textColor = UIColor(white: 0.75, alpha: 1)
            label.textAlignment = .center
            row.addArrangedSubview(label)
            label.snp.makeConstraints { $0.width.equalTo(Layout.columnWidth) }
        }
        root.addSubview(row)
        row.snp.makeConstraints {
            $0.centerX.equalToSuperview()
            $0.bottom.equalTo(disclaimer.snp.top).offset(-Layout.disclaimerGap)
        }
        buttons.snp.remakeConstraints {
            $0.centerX.equalToSuperview()
            $0.height.equalTo(Layout.buttonSize)
            $0.bottom.equalTo(row.snp.top).offset(-Layout.labelGap)
        }
    }

    private func installHints(root: UIView, status: UILabel, buttons: UIStackView) {
        hintLabel.font = .systemFont(ofSize: Layout.hintFont)
        hintLabel.textAlignment = .center
        hintLabel.textColor = UIColor(red: 159.0 / 255, green: 166.0 / 255, blue: 1.0, alpha: 1)
        hintLabel.numberOfLines = 2
        refreshHint()
        root.addSubview(hintLabel)
        hintLabel.snp.makeConstraints {
            $0.leading.trailing.equalToSuperview().inset(Layout.horizontalInset)
            $0.bottom.equalTo(buttons.snp.top).offset(-Layout.hintBottom)
        }
        status.snp.remakeConstraints {
            $0.leading.trailing.equalToSuperview()
            $0.bottom.equalTo(hintLabel.snp.top).offset(-Layout.hintGap)
        }
        hintTimer = Timer.scheduledTimer(withTimeInterval: Layout.hintInterval, repeats: true) { [weak self] _ in
            self?.rotateHint()
        }
    }

    internal func startTimer() {
        guard options.showCallTimer, startedAt == nil else { return }
        startedAt = ProcessInfo.processInfo.systemUptime
        updateTimer()
        callTimer = Timer.scheduledTimer(withTimeInterval: Layout.timerInterval, repeats: true) { [weak self] _ in
            self?.updateTimer()
        }
    }

    internal func update(muted: Bool, failed: Bool, entries: [AICallTranscriptEntry]) {
        micLabel.text = LocalizedChatString(muted ? "AICallLabelUnmute" : "AICallLabelMute")
        userSpoke = entries.contains { $0.isUser && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        hintAllowed = !userSpoke && !muted && !failed
        hintLabel.layer.removeAllAnimations()
        hintLabel.alpha = hintAllowed ? 1 : 0
        if userSpoke { hintTimer?.invalidate(); hintTimer = nil }
    }

    internal func stop() {
        hintTimer?.invalidate()
        callTimer?.invalidate()
        debugTimer?.invalidate()
        hintTimer = nil
        callTimer = nil
        debugTimer = nil
        NotificationCenter.default.removeObserver(self)
    }

    private func refreshHint() {
        hintLabel.text = String(format: LocalizedChatString("AICallTrySaying"), options.sampleHints[hintIndex])
    }

    private func rotateHint() {
        guard hintAllowed, hintLabel.alpha > 0, options.sampleHints.count > 1 else { return }
        UIView.animate(withDuration: Layout.fadeOut, animations: { self.hintLabel.alpha = 0 }) { [weak self] _ in
            guard let self, self.hintAllowed, self.hintTimer != nil else { return }
            self.hintIndex = (self.hintIndex + 1) % self.options.sampleHints.count
            self.refreshHint()
            UIView.animate(withDuration: Layout.fadeIn) { self.hintLabel.alpha = 1 }
        }
    }

    private func updateTimer() {
        guard let startedAt, let pill else { return }
        let seconds = Int(ProcessInfo.processInfo.systemUptime - startedAt)
        let duration = String(format: "%02d:%02d", seconds / 60, seconds % 60)
        pill.text = String(format: LocalizedChatString("AICallDuration"), duration)
        pill.snp.updateConstraints { $0.width.greaterThanOrEqualTo(pill.intrinsicContentSize.width + Layout.pillPadding) }
    }

    private func installDebug(root: UIView, topBar: UIView) {
        debugButton.setTitle("LOG", for: .normal)
        debugButton.addTarget(self, action: #selector(toggleDebug), for: .touchUpInside)
        topBar.addSubview(debugButton)
        debugButton.snp.makeConstraints { $0.trailing.equalToSuperview().inset(Layout.labelGap); $0.centerY.equalToSuperview() }
        debugText.backgroundColor = UIColor.black.withAlphaComponent(0.85)
        debugText.textColor = .systemTeal
        debugText.font = .monospacedSystemFont(ofSize: Layout.labelFont, weight: .regular)
        debugText.isEditable = false
        debugText.isHidden = true
        root.addSubview(debugText)
        debugText.snp.makeConstraints {
            $0.top.equalTo(topBar.snp.bottom)
            $0.leading.trailing.equalToSuperview().inset(Layout.labelGap)
            $0.bottom.equalTo(root.safeAreaLayoutGuide).offset(-Layout.debugBottom)
        }
    }

    @objc private func toggleDebug() {
        debugText.isHidden.toggle()
        debugTimer?.invalidate()
        if !debugText.isHidden {
            refreshDebug()
            debugTimer = Timer.scheduledTimer(withTimeInterval: Layout.debugInterval, repeats: true) { [weak self] _ in
                self?.refreshDebug()
            }
        }
    }

    @objc private func appendLog(_ notification: Notification) {
        guard let line = notification.object as? String else { return }
        logs.append(line)
        if logs.count > Layout.maximumLogLines { logs.removeFirst(logs.count - Layout.maximumLogLines) }
    }

    private func refreshDebug() {
        let followsBottom = debugText.contentSize.height - debugText.contentOffset.y - debugText.bounds.height <= Layout.horizontalInset
        debugText.text = snapshot() + "\n\n" + logs.joined(separator: "\n")
        if followsBottom, !debugText.text.isEmpty {
            debugText.scrollRangeToVisible(NSRange(location: (debugText.text as NSString).length - 1, length: 1))
        }
    }
}

private final class AICallGradientBackground: UIView {
    private static let colorValues: [UInt32] = [0x1B1540, 0x0B0B18, 0x08080F]
    private static let colorComponentMask: UInt32 = 0xFF
    private static let colorComponentScale: CGFloat = 255

    override class var layerClass: AnyClass { CAGradientLayer.self }
    override init(frame: CGRect) {
        super.init(frame: frame)
        let colors: [CGColor] = Self.colorValues.map { colorValue -> CGColor in
            let red = CGFloat((colorValue >> 16) & Self.colorComponentMask) / Self.colorComponentScale
            let green = CGFloat((colorValue >> 8) & Self.colorComponentMask) / Self.colorComponentScale
            let blue = CGFloat(colorValue & Self.colorComponentMask) / Self.colorComponentScale
            return UIColor(red: red, green: green, blue: blue, alpha: 1).cgColor
        }
        (layer as? CAGradientLayer)?.colors = colors
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
