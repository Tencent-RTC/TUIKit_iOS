import SnapKit
import UIKit

final class VoiceLoungeLivingMorePanel: BottomSheetView {
    var onComment: (() -> Void)?
    var onBackgroundMusic: (() -> Void)?
    var onAudioEffects: (() -> Void)?
    var onGiftSettings: (() -> Void)?

    private let settings: VoiceLoungeSettings
    private let livingActions: VoiceLoungeLivingActions
    private let role: VoiceLoungeRole
    private lazy var layoutPanel: VoiceLoungeSeatLayoutPanel = {
        let panel = VoiceLoungeSeatLayoutPanel()
        panel.onConfirm = { [weak self] layout in self?.livingActions.changeLayout(layout) }
        return panel
    }()

    private let musicItem = MoreItemButton(iconName: "livekit_living_setting_music", title: .backgroundMusic)
    private lazy var audioItem = MoreItemButton(
        iconName: role == .host ? "livekit_living_setting_audio" : "livekit_voicelounge_audience_audio",
        title: role == .host ? .audioEffects : LiveKitResources.localizedString("tuilivekit.pusher.audio_effects"),
        compact: role == .audience)
    private let layoutItem = MoreItemButton(iconName: "livekit_living_more", title: .layoutSetting)
    private let transcriberItem = MoreItemButton(iconName: "livekit_voicelounge_transcriber", title: .transcriber)
    private let commentItem = MoreItemButton(iconName: "livekit_living_setting_comment", title: .comment)
    private lazy var giftSettingsItem = MoreItemButton(
        iconName: role == .host ? "livekit_voicelounge_gift_settings" : "livekit_voicelounge_audience_gift_settings",
        title: .giftSettings, compact: role == .audience)

    private let soundSection = MoreSectionView(title: .sectionSound)
    private let interactSection = MoreSectionView(title: .sectionInteract)
    private let contentStack = UIStackView()

    override var sheetHeight: CGFloat {
        (role == .host ? MoreStyle.contentHeight : MoreStyle.audienceContentHeight) + safeAreaInsets.bottom
    }

    init(settings: VoiceLoungeSettings, livingActions: VoiceLoungeLivingActions, role: VoiceLoungeRole = .host) {
        self.settings = settings
        self.livingActions = livingActions
        self.role = role
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupBindings()
    }

    @available(*, unavailable) override init(frame: CGRect) {
        fatalError("init(frame:) is unavailable; use init(settings:livingActions:)")
    }

    func show() {
        if role == .host { transcriberItem.applyTranscriberState(isOn: settings.isTranscriberEnabled) }
        present()
    }

    private func setupViews() {
        sheetTitle = nil
        giftSettingsItem.isAccessibilityElement = true
        giftSettingsItem.accessibilityTraits = .button

        if role == .host {
            soundSection.setItems([musicItem, audioItem])
            // 实时字幕当前随主干隐藏：保留状态同步，但不加入可见行。
            interactSection.setItems([layoutItem, commentItem, giftSettingsItem])
            contentStack.axis = .vertical
            contentStack.spacing = MoreStyle.sectionSpacing
            contentStack.addArrangedSubview(soundSection)
            contentStack.addArrangedSubview(interactSection)
        } else {
            contentStack.axis = .horizontal
            contentStack.distribution = .fillEqually
            contentStack.addArrangedSubview(audioItem)
            contentStack.addArrangedSubview(giftSettingsItem)
        }
        contentView.addSubview(contentStack)
    }

    private func setupConstraints() {
        contentStack.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(MoreStyle.horizontalInset)
            if role == .host {
                make.top.equalToSuperview().offset(MoreStyle.topInset)
            } else {
                make.bottom.equalToSuperview().inset(MoreStyle.audienceBottomInset)
            }
        }
    }

    private func setupBindings() {
        musicItem.addTarget(self, action: #selector(backgroundMusic), for: .touchUpInside)
        audioItem.addTarget(self, action: #selector(audioEffects), for: .touchUpInside)
        layoutItem.addTarget(self, action: #selector(showLayoutPicker), for: .touchUpInside)
        transcriberItem.addTarget(self, action: #selector(toggleTranscriber), for: .touchUpInside)
        commentItem.addTarget(self, action: #selector(comment), for: .touchUpInside)
        giftSettingsItem.addTarget(self, action: #selector(giftSettings), for: .touchUpInside)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard role == .host else { return }
        guard let window else {
            layoutPanel.removeFromSuperview()
            return
        }
        layoutPanel.inheritRoomTheme(from: self)
        if layoutPanel.superview !== window {
            layoutPanel.removeFromSuperview()
            window.addSubview(layoutPanel)
            layoutPanel.snp.remakeConstraints { make in make.edges.equalToSuperview() }
        }
    }
}

extension VoiceLoungeLivingMorePanel {
    @objc private func backgroundMusic() {
        dismiss()
        onBackgroundMusic?()
    }

    @objc private func audioEffects() {
        dismiss()
        onAudioEffects?()
    }

    @objc private func showLayoutPicker() {
        dismiss()
        layoutPanel.show(
            selected: settings.seatLayout, setAsDefault: VoiceLoungeSeatLayout.savedDefault != nil, skin: settings.skin)
    }

    @objc private func toggleTranscriber() {
        let nextEnabled = !settings.isTranscriberEnabled
        let state = VoiceLoungeAITranscriberPanel.State(
            isEnabled: nextEnabled, showOriginal: settings.transcriberShowOriginal, scale: settings.transcriberScale,
            language: settings.transcriberLanguage, saveAsDefault: false)
        livingActions.updateTranscriber(state)
        transcriberItem.applyTranscriberState(isOn: settings.isTranscriberEnabled)
    }

    @objc private func giftSettings() {
        guard isPresented else { return }
        dismissWithCompletion { [weak self] finished in
            guard let self, finished, self.window != nil else { return }
            self.onGiftSettings?()
        }
    }

    @objc private func comment() {
        dismiss()
        onComment?()
    }
}

/// A titled section: a left-aligned caption above a three-column item grid.
private final class MoreSectionView: UIView {
    private let titleLabel = LiveText.voiceLounge(.body, tone: .secondary)
    private let row = UIStackView()

    init(title: String) {
        super.init(frame: .zero)
        titleLabel.text = title
        addSubview(titleLabel)

        row.axis = .horizontal
        row.distribution = .fillEqually
        row.alignment = .top
        addSubview(row)

        titleLabel.snp.makeConstraints { make in make.top.leading.trailing.equalToSuperview() }
        row.snp.makeConstraints { make in
            make.top.equalTo(titleLabel.snp.bottom).offset(MoreStyle.titleToRow)
            make.leading.trailing.bottom.equalToSuperview()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Lays items left-aligned in a fixed three-column grid, padding the trailing
    /// cells with invisible spacers so a short row does not stretch its items.
    func setItems(_ items: [UIView]) {
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        items.forEach(row.addArrangedSubview)
        let padding = max(0, MoreStyle.columns - items.count)
        (0..<padding).forEach { _ in row.addArrangedSubview(UIView()) }
    }
}

final class MoreItemButton: UIControl {
    private let iconBackground = UIView()
    private let iconView = UIImageView()
    private let titleLabel = LiveText.voiceLounge(.control, tone: .secondary, alignment: .center)
    private let originalImage: UIImage?

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.65 : 1 } }

    init(iconName: String, title: String, compact: Bool = false, iconPlateSize: CGFloat? = nil, accent: UIColor? = nil)
    {
        originalImage = LiveKitResources.image(named: iconName)
        super.init(frame: .zero)
        let iconPlate = iconPlateSize ?? (compact ? 44 : MoreStyle.iconPlate)
        iconBackground.backgroundColor = accent ?? VoiceLoungeColor.overlaySoft
        iconBackground.layer.cornerRadius = iconPlate / 2
        iconBackground.isUserInteractionEnabled = false
        addSubview(iconBackground)

        iconView.image = originalImage
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        iconBackground.addSubview(iconView)

        titleLabel.text = title
        if let accent { titleLabel.textColor = accent }
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)
        accessibilityLabel = title

        iconBackground.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(4)
            make.centerX.equalToSuperview()
            make.size.equalTo(iconPlate)
        }
        iconView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(compact ? 22 : MoreStyle.iconSize)
        }
        titleLabel.snp.makeConstraints { make in
            make.top.equalTo(iconBackground.snp.bottom).offset(8)
            make.leading.trailing.equalToSuperview().inset(4)
            make.bottom.equalToSuperview().inset(4)
        }
    }

    func update(iconName: String, title: String, tint: UIColor) {
        iconView.image = LiveKitResources.image(named: iconName)?.withRenderingMode(.alwaysTemplate)
        iconView.tintColor = tint
        titleLabel.text = title
        accessibilityLabel = title
    }

    func applyTranscriberState(isOn: Bool) {
        iconBackground.backgroundColor = isOn ? .white : VoiceLoungeColor.overlaySoft
        iconView.image = originalImage?.withRenderingMode(.alwaysTemplate)
        iconView.tintColor = isOn ? .black : .white
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private enum MoreStyle {
    static let horizontalInset: CGFloat = 20
    static let topInset: CGFloat = 24
    static let titleToRow: CGFloat = 16
    static let sectionSpacing: CGFloat = 24
    static let iconPlate: CGFloat = 50
    static let iconSize: CGFloat = 26
    static let columns = 3
    static let contentHeight: CGFloat = 300
    static let audienceContentHeight: CGFloat = 140
    static let audienceBottomInset: CGFloat = 44
}

private extension String {
    static var sectionSound: String { LiveKitResources.localizedString("tuilivekit.voiceroom.more.section_sound") }
    static var sectionInteract: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.more.section_interact")
    }
    static var backgroundMusic: String { LiveKitResources.localizedString("tuilivekit.voiceroom.living.bgm") }
    static var audioEffects: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.living.host_audio_effects")
    }
    static var layoutSetting: String { LiveKitResources.localizedString("tuilivekit.voiceroom.living.layout_setting") }
    static var transcriber: String { LiveKitResources.localizedString("tuilivekit.voiceroom.caption.title") }
    static var comment: String { LiveKitResources.localizedString("tuilivekit.voiceroom.living.comment") }
    static var giftSettings: String { LiveKitResources.localizedString("tuilivekit.voicelounge.gift_settings.title") }
}

final class VoiceLoungeGiftSettingsPanel: BottomSheetView {
    var onToggleCardEffects: (() -> Void)?
    var onFullscreenEffectsChanged: ((Bool) -> Void)?

    private let cardSwitch = UISwitch()
    private let fullscreenSwitch = UISwitch()
    private let rows = UIStackView()
    private let role: VoiceLoungeRole
    private var isCardEffectsEnabled = true

    override var sheetHeight: CGFloat {
        let cardRowHeight = role == .host ? Style.rowHeight + Style.rowSpacing : 0
        return Style.topInset + Style.rowHeight + cardRowHeight + SheetBottomStyle.inset + safeAreaInsets.bottom
    }

    init(role: VoiceLoungeRole) {
        self.role = role
        super.init(frame: .zero)
        sheetTitle = .giftSettings
        accessibilityViewIsModal = true
        rows.axis = .vertical
        rows.spacing = Style.rowSpacing
        if role == .host {
            addRow(
                title: LiveKitResources.localizedString("tuilivekit.voicelounge.gift_settings.voice_cards"),
                toggle: cardSwitch)
            cardSwitch.addTarget(self, action: #selector(cardEffectsChanged), for: .valueChanged)
        }
        addRow(
            title: LiveKitResources.localizedString("tuilivekit.voicelounge.gift_settings.fullscreen_effects"),
            toggle: fullscreenSwitch)
        contentView.addSubview(rows)
        rows.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(Style.horizontalInset)
            make.top.equalToSuperview().offset(Style.topInset)
        }
        fullscreenSwitch.addTarget(self, action: #selector(fullscreenEffectsChanged), for: .valueChanged)
    }

    func show(fullscreenEffectsEnabled: Bool) {
        fullscreenSwitch.setOn(fullscreenEffectsEnabled, animated: false)
        present()
    }

    func setCardEffects(disabled: Bool, updating: Bool) {
        isCardEffectsEnabled = !disabled
        cardSwitch.setOn(isCardEffectsEnabled, animated: false)
        cardSwitch.isEnabled = !updating
    }

    func applySkin(_ skin: VoiceLoungeSkin) {
        cardSwitch.onTintColor = skin.mid
        fullscreenSwitch.onTintColor = skin.mid
    }

    @objc private func cardEffectsChanged() {
        cardSwitch.setOn(isCardEffectsEnabled, animated: false)
        guard isPresented, cardSwitch.isEnabled else { return }
        onToggleCardEffects?()
    }

    @objc private func fullscreenEffectsChanged() {
        guard isPresented else { return }
        onFullscreenEffectsChanged?(fullscreenSwitch.isOn)
    }

    override func accessibilityPerformEscape() -> Bool {
        guard isPresented else { return false }
        dismiss()
        return true
    }

    private func addRow(title: String, toggle: UISwitch) {
        let row = UIView()
        row.backgroundColor = Style.rowBackground
        row.layer.cornerRadius = Style.rowHeight / 2
        let label = LiveText.voiceLounge(.body, text: title)
        label.isAccessibilityElement = false
        label.numberOfLines = 2
        toggle.accessibilityLabel = title
        toggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        row.addSubview(label)
        row.addSubview(toggle)
        rows.addArrangedSubview(row)
        row.snp.makeConstraints { make in make.height.equalTo(Style.rowHeight) }
        label.snp.makeConstraints { make in
            make.leading.equalToSuperview().inset(Style.rowInset)
            make.centerY.equalToSuperview()
            make.trailing.lessThanOrEqualTo(toggle.snp.leading).offset(-Style.rowSpacing)
        }
        toggle.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(Style.rowInset)
            make.centerY.equalToSuperview()
        }
    }

    private enum Style {
        static let rowBackground = UIColor(red: 22 / 255, green: 23 / 255, blue: 31 / 255, alpha: 1)
        static let topInset: CGFloat = 60
        static let horizontalInset: CGFloat = 20
        static let rowHeight: CGFloat = 54
        static let rowSpacing: CGFloat = 12
        static let rowInset: CGFloat = 16
    }
}
