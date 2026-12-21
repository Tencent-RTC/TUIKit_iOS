import Combine
import SnapKit
import UIKit

final class VoiceLoungeVoiceChangerPanel: BottomSheetView {
    enum Tab: Int, CaseIterable {
        case basic
        case ai
    }

    private let ambientView = VoiceChangerAmbientView()
    private let tabBar = VoiceChangerTabBar()
    private let container = UIView()
    private let downloadStatus = VoiceChangerDownloadStatusView()
    private var contentTop: Constraint?
    private var modelSubscription: AnyCancellable?
    private var modelAvailabilitySubscription: AnyCancellable?
    private var backgroundSubscription: AnyCancellable?
    private var roomSubscription: AnyCancellable?
    /// 录音与回放的试听浮层，盖在角色卡片上方。
    private let talkView = VoiceTalkPreviewView()
    private var tabViews: [Tab: UIView] = [:]
    private var currentTab: Tab = .ai
    private var aiAccent: [UIColor] = []
    private var basicAccent: [UIColor] = []

    override var sheetHeight: CGFloat {
        VoiceChangerStyle.tabBarTop + VoiceChangerStyle.tabBarHeight + VoiceChangerAITabView.contentHeight
    }
    override var dimsBackground: Bool { true }

    init() {
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupBindings()
    }

    @available(*, unavailable) override init(frame: CGRect) { fatalError("init(frame:) is unavailable; use init()") }

    func show(initialTab: Tab = .ai) {
        guard !isPresented else { return }
        selectTab(initialTab, animated: false)
        present()
    }

    func applySkin(_ skin: VoiceLoungeSkin) { downloadStatus.setColors([skin.light, skin.mid]) }

    override func sheetWillPresent() { bindSelectedTab() }

    override func sheetWillDismiss() {
        stopPreview()
        unbindModel()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopPreview(immediate: true)
            unbindModel()
            backgroundSubscription = nil
            roomSubscription = nil
        } else {
            roomSubscription = VoiceChangerStore.shared.changes.map { VoiceChangerStore.shared.roomGeneration }.prepend(
                VoiceChangerStore.shared.roomGeneration
            ).removeDuplicates().dropFirst().sink { [weak self] _ in
                guard let self else { return }
                self.stopPreview(immediate: true)
            }
            backgroundSubscription = NotificationCenter.default.publisher(
                for: UIApplication.willResignActiveNotification
            ).sink { [weak self] _ in
                guard let self else { return }
                self.stopPreview()
            }
            if isPresented { bindSelectedTab(prepare: false) }
        }
    }

    private func stopPreview(immediate: Bool = false) {
        talkView.close(immediate: immediate)
        let aiTab = tabViews[.ai] as? VoiceChangerAITabView
        aiTab?.invalidatePendingActions()
        aiTab?.stopPlaying()
        aiTab?.cancelHold()
        (tabViews[.basic] as? VoiceChangerBasicTabView)?.cancelHold()
    }

    private func setupViews() {
        sheetTitle = nil
        // 隐藏默认底部面板顶部的小横杠（按产品要求）。
        contentView.handleVisible = false
        // 整张面板（含 tab 栏）共用一层氛围底，避免 tab 栏与内容区割裂。
        contentView.insertSubview(ambientView, at: 0)
        contentView.addSubview(tabBar)
        contentView.addSubview(downloadStatus)
        contentView.addSubview(container)
        Tab.allCases.forEach { tab in
            let view = makeTabView(for: tab)
            view.isHidden = tab != currentTab
            tabViews[tab] = view
            container.addSubview(view)
            view.snp.makeConstraints { make in make.edges.equalToSuperview() }
        }
        contentView.addSubview(talkView)
    }

    private func setupConstraints() {
        ambientView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        talkView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        tabBar.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalToSuperview().offset(VoiceChangerStyle.tabBarTop)
            make.height.equalTo(VoiceChangerStyle.tabBarHeight)
        }
        downloadStatus.snp.makeConstraints { make in
            make.top.equalTo(tabBar.snp.bottom).offset(VoiceChangerStyle.downloadTopGap)
            make.leading.trailing.equalToSuperview().inset(VoiceChangerStyle.downloadHorizontalInset)
            make.height.equalTo(VoiceChangerStyle.downloadStatusHeight)
        }
        container.snp.makeConstraints { make in
            contentTop = make.top.equalTo(tabBar.snp.bottom).constraint
            make.leading.trailing.equalToSuperview()
            make.bottom.equalToSuperview()
        }
    }

    private func setupBindings() {
        tabBar.onSelect = { [weak self] tab in self?.selectTab(tab, animated: true) }
        tabBar.onClose = { [weak self] in self?.dismiss() }
    }

    private func makeTabView(for tab: Tab) -> UIView {
        let isVoiceActionAllowed = { [weak self] in
            guard let self else { return false }
            return self.isPresented && self.currentTab == tab && self.window != nil
        }
        switch tab {
        case .basic:
            let view = VoiceChangerBasicTabView()
            view.isVoiceActionAllowed = isVoiceActionAllowed
            view.onAccentChange = { [weak self] colors in
                guard let self else { return }
                self.basicAccent = colors
                if self.currentTab == .basic { self.ambientView.setColors(colors) }
            }
            view.onTalkPress = { [weak self] target in self?.talkView.begin(target) }
            view.onTalkRelease = { [weak self] in self?.talkView.end() }
            view.onTalkCancel = { [weak self] in self?.talkView.close() }
            return view
        case .ai:
            let view = VoiceChangerAITabView()
            view.isVoiceActionAllowed = isVoiceActionAllowed
            view.onAccentChange = { [weak self] colors in
                guard let self else { return }
                self.aiAccent = colors
                if self.currentTab == .ai { self.ambientView.setColors(colors) }
            }
            view.onTalkPress = { [weak self] target in self?.talkView.begin(target) }
            view.onTalkRelease = { [weak self] in self?.talkView.end() }
            view.onTalkCancel = { [weak self] in self?.talkView.close() }
            return view
        }
    }

    private func selectTab(_ tab: Tab, animated: Bool) {
        switch tab {
        case .ai: ambientView.setColors(aiAccent)
        case .basic: ambientView.setColors(basicAccent)
        }
        guard currentTab != tab || !animated else {
            tabBar.setSelected(tab)
            return
        }
        tabViews[currentTab]?.isHidden = true
        tabViews[tab]?.isHidden = false
        currentTab = tab
        tabBar.setSelected(tab)
        stopPreview()
        if isPresented { bindSelectedTab() }
        updateSheetHeight(animated: animated)
    }

    private func bindSelectedTab(prepare: Bool = true) {
        unbindModel()
        guard currentTab == .ai, window != nil else {
            setStatusVisible(false)
            return
        }
        if prepare { VoiceChangerAIEngine.prepareModel() }
        modelSubscription = VoiceChangerAIEngine.modelDownload.states.removeDuplicates().sink { [weak self] state in
            guard let self, self.isPresented, self.currentTab == .ai else { return }
            self.setStatusVisible(self.downloadStatus.render(state))
        }
        modelAvailabilitySubscription = VoiceChangerAIEngine.modelDownload.states.map { _ in
            VoiceChangerAIEngine.canUseAI
        }.removeDuplicates().sink { [weak self] _ in
            guard let self, self.isPresented, self.currentTab == .ai else { return }
            (self.tabViews[.ai] as? VoiceChangerAITabView)?.renderModelAvailability()
        }
    }

    private func unbindModel() {
        modelSubscription = nil
        modelAvailabilitySubscription = nil
    }

    private func setStatusVisible(_ visible: Bool) {
        guard downloadStatus.isHidden == visible else { return }
        downloadStatus.isHidden = !visible
        contentTop?.update(offset: visible ? VoiceChangerStyle.downloadHeight : 0)
    }
}

private final class VoiceChangerDownloadStatusView: UIView {
    private let titleLabel = LiveText(.caption, tone: .secondary)
    private lazy var outline = BidirectionalProgressOutline(in: layer, lineWidth: 2)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        isUserInteractionEnabled = false
        clipsToBounds = true
        backgroundColor = UIColor.white.withAlphaComponent(0.14)
        layer.cornerRadius = VoiceChangerStyle.downloadStatusHeight / 2
        layer.borderColor = VoiceLoungeColor.overlayHair.cgColor
        layer.borderWidth = 1
        let skin = VoiceLoungeSkin.defaultSkin
        setColors([skin.light, skin.mid])
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)
        titleLabel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(VoiceChangerStyle.downloadStatusHeight / 2)
            make.centerY.equalToSuperview()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        outline.layout(in: bounds)
    }

    func setColors(_ colors: [UIColor]) { outline.setColors(colors) }

    func render(_ state: VoiceChangerModelDownload.State) -> Bool {
        switch state {
        case .downloading(let percent):
            let percentage = NumberFormatter.localizedString(
                from: NSNumber(value: Double(percent) / 100), number: .percent)
            titleLabel.text = LiveKitResources.localizedFormat(
                "tuilivekit.voiceroom.voice.model_downloading", percentage)
            outline.updateProgress(CGFloat(percent) / 100)
            return true
        case .failed:
            titleLabel.text = LiveKitResources.localizedString("tuilivekit.voiceroom.voice.model_download_failed")
            outline.updateProgress(0)
            return true
        case .ready, .idle, .checkingCache: return false
        }
    }
}

// MARK: - Ambient background

/// 面板氛围底：深色底盖住通用面板的蓝色光斑，再叠当前角色主色的自上而下整体渐变；自带拖拽把手。
private final class VoiceChangerAmbientView: UIView {
    private let base = CAShapeLayer()
    private let tint = CAGradientLayer()
    private let tintMask = CAShapeLayer()
    private let handle = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        base.fillColor = UIColor(red: 0.078, green: 0.063, blue: 0.098, alpha: 0.95).cgColor
        layer.addSublayer(base)
        tint.startPoint = CGPoint(x: 0.5, y: 0)
        tint.endPoint = CGPoint(x: 0.5, y: 1)
        tint.mask = tintMask
        layer.addSublayer(tint)
        handle.backgroundColor = UIColor.white.withAlphaComponent(0.2).cgColor
        handle.cornerRadius = 2
        // 按产品要求去掉顶部小横杠。
        handle.isHidden = true
        layer.addSublayer(handle)
        setColors([])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setColors(_ colors: [UIColor]) {
        let c1 = colors.first ?? VoiceChangerStyle.accent
        let c2 = colors.last ?? VoiceChangerStyle.accent
        let alpha: CGFloat = colors.isEmpty ? 0.6 : 1
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.3)
        tint.colors = [
            c1.withAlphaComponent(0.42 * alpha).cgColor, c2.withAlphaComponent(0.22 * alpha).cgColor,
            c2.withAlphaComponent(0.08 * alpha).cgColor,
        ]
        tint.locations = [0, 0.45, 1]
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(
            roundedRect: bounds, byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: 26, height: 26)
        ).cgPath
        base.frame = bounds
        base.path = path
        tint.frame = bounds
        tintMask.frame = bounds
        tintMask.path = path
        handle.frame = CGRect(x: (bounds.width - 36) / 2, y: 8, width: 36, height: 4)
    }
}

// MARK: - Tab bar

private final class VoiceChangerTabBar: UIView {
    var onSelect: ((VoiceLoungeVoiceChangerPanel.Tab) -> Void)?
    var onClose: (() -> Void)?

    private let basicButton = TabButton(title: .voiceTabBasic)
    private let aiButton = TabButton(title: .voiceTabAI)
    private let newBadge = VoiceChangerNewBadge()
    private let closeButton = UIButton(type: .system)
    private let indicator = UIView()
    private var buttons: [TabButton] { [basicButton, aiButton] }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
        setupConstraints()
        setupBindings()
        setSelected(.ai)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSelected(_ tab: VoiceLoungeVoiceChangerPanel.Tab) {
        let selected = buttons[tab.rawValue]
        buttons.enumerated().forEach { index, button in button.setSelected(index == tab.rawValue) }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
            self.indicator.snp.remakeConstraints { make in
                make.centerX.equalTo(selected)
                make.bottom.equalToSuperview()
                make.height.equalTo(3)
                make.width.equalTo(20)
            }
            self.layoutIfNeeded()
        }
    }

    private func setupViews() {
        buttons.forEach(addSubview)
        addSubview(newBadge)
        addSubview(indicator)
        addSubview(closeButton)

        indicator.backgroundColor = VoiceChangerStyle.accent
        indicator.layer.cornerRadius = 1.5

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.tintColor = UIColor.white.withAlphaComponent(0.85)
        closeButton.backgroundColor = VoiceLoungeColor.overlaySoft
        closeButton.layer.cornerRadius = 15
    }

    private func setupConstraints() {
        basicButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(20)
            make.centerY.equalToSuperview()
        }
        aiButton.snp.makeConstraints { make in
            make.leading.equalTo(basicButton.snp.trailing).offset(24)
            make.centerY.equalToSuperview()
        }
        newBadge.snp.makeConstraints { make in
            // 对齐设计稿 .vc2-tab-badge：贴「AI 变声」标题右上角；顶部不超过 tab 栏上沿，
            // tab 栏本身已下移留白（tabBarTop），避免徽章被面板顶边裁掉。
            make.leading.equalTo(aiButton.snp.trailing).offset(-2)
            make.bottom.equalTo(aiButton.snp.top).offset(6)
            make.top.greaterThanOrEqualToSuperview()
        }
        closeButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(16)
            make.centerY.equalToSuperview()
            make.size.equalTo(30)
        }
        indicator.snp.makeConstraints { make in
            make.centerX.equalTo(aiButton)
            make.bottom.equalToSuperview()
            make.height.equalTo(3)
            make.width.equalTo(20)
        }
    }

    private func setupBindings() {
        basicButton.onTap = { [weak self] in self?.onSelect?(.basic) }
        aiButton.onTap = { [weak self] in self?.onSelect?(.ai) }
        closeButton.addTarget(self, action: #selector(tapClose), for: .touchUpInside)
    }

    @objc private func tapClose() { onClose?() }
}

private final class TabButton: UIControl {
    var onTap: (() -> Void)?

    private let titleLabel = LiveText.voiceLounge(.sheetTitle, tone: .primary)

    init(title: String) {
        super.init(frame: .zero)
        titleLabel.text = title
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)
        titleLabel.snp.makeConstraints { make in make.edges.equalToSuperview() }
        addTarget(self, action: #selector(tap), for: .touchUpInside)
        setSelected(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSelected(_ selected: Bool) {
        titleLabel.textColor = selected ? .white : UIColor.white.withAlphaComponent(0.45)
        titleLabel.font =
            selected
            ? VoiceLoungeFont.scaled(.systemFont(ofSize: 17, weight: .semibold))
            : VoiceLoungeFont.scaled(.systemFont(ofSize: 15, weight: .regular))
    }

    @objc private func tap() { onTap?() }
}

private final class VoiceChangerNewBadge: UIView {
    private let label = LiveText.voiceLounge(.caption, tone: .primary)
    private let gradient = CAGradientLayer()

    init() {
        super.init(frame: .zero)
        gradient.colors = VoiceChangerStyle.pinkPurpleGradient.map(\.cgColor)
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(gradient)
        label.text = "New"
        // 粗斜体，视觉与 "HOT" / "NEW" 卡片角标保持一致。
        label.font = UIFont.italicSystemFont(ofSize: 11).voiceChangerBoldItalic
        addSubview(label)
        label.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(6)
            make.top.bottom.equalToSuperview().inset(2)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds
        gradient.cornerRadius = bounds.height / 2
    }
}

enum VoiceChangerStyle {
    static let crownInk = UIColor(red: 0x4A / 255, green: 0x2A / 255, blue: 0, alpha: 1)

    static func crownImage(pointSize: CGFloat, color: UIColor) -> UIImage? {
        UIImage(systemName: "crown.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize))?
            .withTintColor(color, renderingMode: .alwaysOriginal)
    }

    static let accent = UIColor(red: 0.74, green: 0.45, blue: 1, alpha: 1)
    static let pinkPurpleGradient = [
        UIColor(red: 1, green: 0x6B / 255, blue: 0xAD / 255, alpha: 1),
        UIColor(red: 0x9E / 255, green: 0x66 / 255, blue: 0xF2 / 255, alpha: 1),
    ]
    /// 「我的」tab 的氛围底主色，与 Android `DEFAULT_C1 / DEFAULT_C2`（#7b5cff / #ff5fa2）一致。
    static let defaultGradient: [UIColor] = [
        UIColor(red: 123 / 255, green: 92 / 255, blue: 1, alpha: 1),
        UIColor(red: 1, green: 95 / 255, blue: 162 / 255, alpha: 1),
    ]
    // 顶部横杠已去掉，字体贴近顶边，只留给「New」徽章最小的呼吸空间。
    static let tabBarTop: CGFloat = 14
    static let tabBarHeight: CGFloat = 44
    static let downloadTopGap: CGFloat = 5
    static let downloadHorizontalInset: CGFloat = 16
    static let downloadStatusHeight: CGFloat = 26
    static let downloadHeight = downloadTopGap + downloadStatusHeight
    static let footerBottomGap: CGFloat = 47
}

private extension String {
    static var voiceTabBasic: String { LiveKitResources.localizedString("tuilivekit.voiceroom.voice.tab_basic") }
    static var voiceTabAI: String { LiveKitResources.localizedString("tuilivekit.voiceroom.voice.tab_ai") }
}
