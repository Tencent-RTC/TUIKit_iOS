import UIKit
import SnapKit
import Combine
import AtomicXCore

public final class RoomVideoEffectView: UIView {

    public weak var routerContext: RouterContext?

    private let roomID: String
    private var cancellableSet = Set<AnyCancellable>()

    private let navBar = UIView()
    private let navBarContent = UIView()
    private let navBackButton = UIButton(type: .custom)
    private let navBackIcon = UIImageView()
    private let navTitleLabel = UILabel()
    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let preview = UIView()
    private let beautySwitchRow = UIStackView()
    private let beautyLabel = UILabel()
    private let resetButton = RoomVideoEffectResetButton(type: .custom)
    private let toggle = UISwitch()
    private let smoothRow = RoomVideoEffectBeautyRow()
    private let whiteningRow = RoomVideoEffectBeautyRow()
    private let ruddyRow = RoomVideoEffectBeautyRow()

    private let beautyStore = BaseBeautyStore.shared
    private var hasSyncedBeauty = false
    private var isBeautyEnabled = false
    private var localParticipant: RoomParticipant?
    private var renderer: RoomParticipantView?
    private var isRendererActive = false
    private var isPreviewReleased = false

    public init(roomID: String) {
        self.roomID = roomID
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        applyTexts()
        updateBeautyControls()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            RoomKitThemeController.unregister(self)
            return
        }
        RoomKitThemeController.register(self) { [weak self] in self?.applyTheme() }
        applyTheme()
        updatePlayback()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        applyTheme()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        updatePlayback()
    }

    public override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        scrollView.contentInset.bottom = max(safeAreaInsets.bottom, 34)
    }

    public func releasePreview() {
        isPreviewReleased = true
        setRendererActive(false)
    }

    private func setupViews() {
        contentView.addSubview(preview)
        contentView.addSubview(beautySwitchRow)
        contentView.addSubview(smoothRow)
        contentView.addSubview(whiteningRow)
        contentView.addSubview(ruddyRow)
        scrollView.addSubview(contentView)
        addSubview(scrollView)
        addSubview(navBar)
        navBar.addSubview(navBarContent)
        navBackButton.addSubview(navBackIcon)
        navBarContent.addSubview(navBackButton)
        navBarContent.addSubview(navTitleLabel)
        [beautyLabel, UIView(), resetButton, toggle].forEach { beautySwitchRow.addArrangedSubview($0) }
        smoothRow.slider.onValueChanged = { [weak self] level in self?.setSmoothLevel(level) }
        whiteningRow.slider.onValueChanged = { [weak self] level in self?.setWhiteningLevel(level) }
        ruddyRow.slider.onValueChanged = { [weak self] level in self?.setRuddyLevel(level) }
    }

    private func setupConstraints() {
        navBar.snp.makeConstraints {
            $0.top.leading.trailing.equalToSuperview()
            $0.bottom.equalTo(safeAreaLayoutGuide.snp.top).offset(52)
        }
        navBarContent.snp.makeConstraints {
            $0.leading.trailing.bottom.equalToSuperview()
            $0.height.equalTo(52)
        }
        navBackButton.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(8)
            $0.centerY.equalToSuperview()
            $0.size.equalTo(40)
        }
        navBackIcon.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.size.equalTo(22)
        }
        navTitleLabel.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.leading.greaterThanOrEqualToSuperview().offset(72)
            $0.trailing.lessThanOrEqualToSuperview().offset(-72)
        }
        scrollView.snp.makeConstraints {
            $0.top.equalTo(navBar.snp.bottom)
            $0.leading.trailing.equalToSuperview()
            $0.bottom.equalTo(safeAreaLayoutGuide)
        }
        contentView.snp.makeConstraints {
            $0.edges.equalTo(scrollView.contentLayoutGuide)
            $0.width.equalTo(scrollView.frameLayoutGuide)
        }
        preview.snp.makeConstraints {
            $0.top.equalToSuperview().offset(12)
            $0.leading.trailing.equalToSuperview().inset(16)
            $0.height.equalTo(preview.snp.width)
        }
        beautySwitchRow.snp.makeConstraints {
            $0.top.equalTo(preview.snp.bottom).offset(12)
            $0.leading.trailing.equalToSuperview().inset(16)
            $0.height.equalTo(44)
        }
        resetButton.snp.makeConstraints { $0.size.equalTo(32) }
        smoothRow.snp.makeConstraints {
            $0.top.equalTo(beautySwitchRow.snp.bottom)
            $0.leading.trailing.equalToSuperview().inset(16)
        }
        whiteningRow.snp.makeConstraints {
            $0.top.equalTo(smoothRow.snp.bottom)
            $0.leading.trailing.equalToSuperview().inset(16)
        }
        ruddyRow.snp.makeConstraints {
            $0.top.equalTo(whiteningRow.snp.bottom)
            $0.leading.trailing.equalToSuperview().inset(16)
            $0.bottom.equalToSuperview().offset(-12)
        }
    }

    private func setupStyles() {
        backgroundColor = UIColor.roomKitBgCanvas
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        navBackButton.layer.cornerRadius = 20
        navBackIcon.isUserInteractionEnabled = false
        navBackIcon.image = RoomKitResources.image(named: "roomkit_icon_back")?.withRenderingMode(.alwaysTemplate)
        navBackIcon.tintColor = UIColor.roomKitFgPrimary
        navBackButton.accessibilityLabel = RoomKitResources.localizedString("roomkit.common.back")
        navTitleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        navTitleLabel.textAlignment = .center
        navTitleLabel.textColor = UIColor.roomKitFgPrimary
        preview.backgroundColor = UIColor.roomKitBgVideo
        preview.layer.cornerRadius = 12
        preview.layer.masksToBounds = true
        beautySwitchRow.axis = .horizontal
        beautySwitchRow.alignment = .center
        beautySwitchRow.spacing = 12
        beautyLabel.font = .systemFont(ofSize: 15)
        beautyLabel.textColor = UIColor.roomKitFgPrimary
        beautyLabel.setContentHuggingPriority(.required, for: .horizontal)
        resetButton.layer.cornerRadius = 8
        resetButton.setImage(RoomKitResources.image(named: "roomkit_icon_reset"), for: .normal)
        resetButton.tintColor = UIColor.roomKitFgSecondary
        resetButton.accessibilityLabel = RoomKitResources.localizedString("roomkit.beauty.reset")
        resetButton.setContentHuggingPriority(.required, for: .horizontal)
        resetButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        toggle.applyRoomKitStyle()
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        toggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        toggle.accessibilityLabel = RoomKitResources.localizedString("roomkit.beauty.title")
    }

    private func setupBindings() {
        navBackButton.addTarget(self, action: #selector(handleNavBarBack), for: .touchUpInside)
        navBackButton.addTarget(self, action: #selector(handleNavBarBackHighlight), for: [.touchDown, .touchDragEnter])
        navBackButton.addTarget(self, action: #selector(handleNavBarBackUnhighlight),
                                for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        resetButton.addTarget(self, action: #selector(handleResetTap), for: .touchUpInside)
        toggle.addTarget(self, action: #selector(handleToggleChanged), for: .valueChanged)

        beautyStore.state.subscribe()
            .receive(on: RunLoop.main)
            .sink { [weak self] state in self?.updateBeauty(state) }
            .store(in: &cancellableSet)

        RoomParticipantStore.create(roomID: roomID).state
            .subscribe(StatePublisherSelector(keyPath: \RoomParticipantState.localParticipant))
            .receive(on: RunLoop.main)
            .sink { [weak self] participant in self?.updateLocalParticipant(participant) }
            .store(in: &cancellableSet)

        NotificationCenter.default.addObserver(self, selector: #selector(handleLanguageChanged),
                                               name: RoomKitResources.languageDidChangeNotification, object: nil)
    }

    private func applyTexts() {
        navTitleLabel.text = .videoEffectTitle
        beautyLabel.text = .beautyTitle
        smoothRow.name = .beautySmooth
        whiteningRow.name = .beautyWhitening
        ruddyRow.name = .beautyRuddy
    }

    private func applyTheme() {
        RoomKitThemeController.apply(to: self)
        RoomKitThemeController.performUpdate(in: self) {
            backgroundColor = .roomKitBgCanvas
            navBar.backgroundColor = .roomKitBgSurface
            navTitleLabel.textColor = .roomKitFgPrimary
            navBackIcon.tintColor = .roomKitFgPrimary
            beautyLabel.textColor = .roomKitFgPrimary
            resetButton.tintColor = .roomKitFgSecondary
            toggle.applyRoomKitStyle()
        }
        RoomKitThemeController.applyToHierarchy(self)
    }

    private func updateBeauty(_ state: BaseBeautyState) {
        if !hasSyncedBeauty {
            hasSyncedBeauty = true
            isBeautyEnabled = state.smoothLevel > 0 || state.whitenessLevel > 0 || state.ruddyLevel > 0
        }
        guard isBeautyEnabled else { return }
        smoothRow.level = Self.toSliderLevel(state.smoothLevel)
        whiteningRow.level = Self.toSliderLevel(state.whitenessLevel)
        ruddyRow.level = Self.toSliderLevel(state.ruddyLevel)
        updateBeautyControls()
    }

    private func setBeautyEnabled(_ enabled: Bool) {
        guard hasSyncedBeauty, isBeautyEnabled != enabled else { return }
        isBeautyEnabled = enabled
        if enabled {
            applyBeautyLevels()
        } else {
            beautyStore.reset()
        }
        updateBeautyControls()
    }

    private func resetBeauty() {
        guard isBeautyEnabled else { return }
        smoothRow.level = 0
        whiteningRow.level = 0
        ruddyRow.level = 0
        beautyStore.reset()
        updateBeautyControls()
    }

    private func setSmoothLevel(_ level: Int) {
        smoothRow.level = level
        if isBeautyEnabled { beautyStore.setSmoothLevel(smoothLevel: Self.toSdkLevel(level)) }
    }

    private func setWhiteningLevel(_ level: Int) {
        whiteningRow.level = level
        if isBeautyEnabled { beautyStore.setWhitenessLevel(whitenessLevel: Self.toSdkLevel(level)) }
    }

    private func setRuddyLevel(_ level: Int) {
        ruddyRow.level = level
        if isBeautyEnabled { beautyStore.setRuddyLevel(ruddyLevel: Self.toSdkLevel(level)) }
    }

    private func applyBeautyLevels() {
        beautyStore.setSmoothLevel(smoothLevel: Self.toSdkLevel(smoothRow.level))
        beautyStore.setWhitenessLevel(whitenessLevel: Self.toSdkLevel(whiteningRow.level))
        beautyStore.setRuddyLevel(ruddyLevel: Self.toSdkLevel(ruddyRow.level))
    }

    private func updateBeautyControls() {
        toggle.isOn = isBeautyEnabled
        resetButton.isEnabled = isBeautyEnabled
        resetButton.alpha = isBeautyEnabled ? 1 : 0.4
        smoothRow.isEnabled = isBeautyEnabled
        whiteningRow.isEnabled = isBeautyEnabled
        ruddyRow.isEnabled = isBeautyEnabled
    }

    private func updateLocalParticipant(_ participant: RoomParticipant?) {
        localParticipant = participant.flatMap { $0.userID.isEmpty ? nil : $0 }
        updatePlayback()
    }

    private func updatePlayback() {
        guard !isPreviewReleased else { return }
        let isActive = window != nil && bounds.width > 0 && localParticipant?.cameraStatus == .on
        if isActive, renderer == nil { createRenderer() }
        setRendererActive(isActive)
    }

    private func createRenderer() {
        guard let participant = localParticipant else { return }
        let videoView = RoomParticipantView(streamType: .camera, participant: participant)
        renderer = videoView
        preview.addSubview(videoView)
        videoView.snp.makeConstraints { $0.edges.equalToSuperview() }
        setRendererActive(false)
        videoView.setFillMode(fillMode: .fill)
    }

    private func setRendererActive(_ active: Bool) {
        guard isRendererActive != active else { return }
        isRendererActive = active
        renderer?.setActive(isActive: active)
    }

    private static func toSdkLevel(_ level: Int) -> Float { Float(level) / maxSliderLevel * maxSdkLevel }

    private static func toSliderLevel(_ level: Float) -> Int { Int((level / maxSdkLevel * maxSliderLevel).rounded()) }

    private static let maxSliderLevel: Float = 100
    private static let maxSdkLevel: Float = 9
}

private final class RoomVideoEffectBeautyRow: UIView {

    let slider = RoomSlider()

    var name = "" {
        didSet { nameLabel.text = name }
    }

    var level = 0 {
        didSet {
            slider.value = level
            valueLabel.text = String(level)
        }
    }

    var isEnabled = true {
        didSet {
            alpha = isEnabled ? 1 : 0.4
            slider.isEnabled = isEnabled
        }
    }

    private let stack = UIStackView()
    private let nameLabel = UILabel()
    private let valueLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
        setupConstraints()
        setupStyles()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        [nameLabel, slider, valueLabel].forEach { stack.addArrangedSubview($0) }
        addSubview(stack)
    }

    private func setupConstraints() {
        snp.makeConstraints { $0.height.equalTo(44) }
        stack.snp.makeConstraints { $0.edges.equalToSuperview() }
        nameLabel.snp.makeConstraints { $0.width.greaterThanOrEqualTo(40) }
        valueLabel.snp.makeConstraints { $0.width.greaterThanOrEqualTo(28) }
    }

    private func setupStyles() {
        stack.axis = .horizontal
        stack.alignment = .fill
        stack.spacing = 12
        nameLabel.font = .systemFont(ofSize: 13)
        nameLabel.textColor = UIColor.roomKitFgSecondary
        nameLabel.setContentHuggingPriority(.required, for: .horizontal)
        nameLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        valueLabel.textColor = UIColor.roomKitFgTertiary
        valueLabel.textAlignment = .right
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)
        valueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        alpha = isEnabled ? 1 : 0.4
    }
}

private final class RoomVideoEffectResetButton: UIButton {

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? UIColor.roomKitBgPress : .clear }
    }
}

extension RoomVideoEffectView {

    @objc private func handleNavBarBack() {
        routerContext?.pop(animated: true)
    }

    @objc private func handleNavBarBackHighlight() {
        navBackButton.alpha = 0.72
    }

    @objc private func handleNavBarBackUnhighlight() {
        navBackButton.alpha = 1
    }

    @objc private func handleResetTap() {
        resetBeauty()
    }

    @objc private func handleToggleChanged() {
        setBeautyEnabled(toggle.isOn)
    }

    @objc private func handleLanguageChanged() {
        applyTexts()
    }
}

extension String {
    fileprivate static var videoEffectTitle: String { RoomKitResources.localizedString("roomkit.settings.video_effect_title") }
    fileprivate static var beautyTitle: String { RoomKitResources.localizedString("roomkit.beauty.title") }
    fileprivate static var beautySmooth: String { RoomKitResources.localizedString("roomkit.beauty.smooth") }
    fileprivate static var beautyWhitening: String { RoomKitResources.localizedString("roomkit.beauty.whitening") }
    fileprivate static var beautyRuddy: String { RoomKitResources.localizedString("roomkit.beauty.ruddy") }
}
