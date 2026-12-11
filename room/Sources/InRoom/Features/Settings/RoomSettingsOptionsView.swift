import UIKit
import SnapKit
import AtomicXCore

final class RoomSettingsOptionsView: UIView {

    enum Mode {
        case resolution
        case language
        case theme
    }

    var onBack: (() -> Void)?

    private let mode: Mode
    private var rows: [RoomSettingsRow] = []

    private let navBar = UIView()
    private let navBarContent = UIView()
    private let navBackButton = UIButton(type: .custom)
    private let navBackIcon = UIImageView()
    private let navTitleLabel = UILabel()
    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let section = RoomSettingsSection()

    init(mode: Mode) {
        self.mode = mode
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        configureMode()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            applyTheme()
        }
    }

    private func setupViews() {
        contentView.addSubview(section)
        scrollView.addSubview(contentView)
        addSubview(scrollView)
        addSubview(navBar)
        navBar.addSubview(navBarContent)
        navBackButton.addSubview(navBackIcon)
        navBarContent.addSubview(navBackButton)
        navBarContent.addSubview(navTitleLabel)
        navBackButton.addTarget(self, action: #selector(handleNavBarBack), for: .touchUpInside)
        navBackButton.addTarget(self, action: #selector(handleNavBarBackHighlight), for: [.touchDown, .touchDragEnter])
        navBackButton.addTarget(self, action: #selector(handleNavBarBackUnhighlight),
                                for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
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
        section.snp.makeConstraints {
            $0.top.equalToSuperview().offset(12)
            $0.leading.trailing.equalToSuperview().inset(16)
            $0.bottom.equalToSuperview().offset(-16)
        }
    }

    private func setupStyles() {
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never

        navBar.backgroundColor = UIColor.roomKitBgSurface
        navBackButton.layer.cornerRadius = 20
        navBackIcon.isUserInteractionEnabled = false
        navBackIcon.image = RoomKitResources.image(named: "roomkit_icon_back")
        navBackButton.accessibilityLabel = RoomKitResources.localizedString("roomkit.common.back")
        navTitleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        navTitleLabel.textAlignment = .center
        navTitleLabel.textColor = UIColor.roomKitFgPrimary
        navTitleLabel.text = title
        applyTheme()
    }

    private func setupBindings() {
        RoomKitThemeController.bind(self) { [weak self] in self?.applyTheme() }
        NotificationCenter.default.addObserver(self, selector: #selector(handleLanguageChanged),
                                               name: RoomKitResources.languageDidChangeNotification, object: nil)
    }

    private func configureMode() {
        for (index, option) in options.enumerated() {
            let row = RoomSettingsRow(style: .option)
            row.title = option.title
            row.isChecked = option.isSelected
            row.onTap = { [weak self] in
                self?.select(at: index)
            }
            rows.append(row)
            section.addRow(row)
        }
    }

    private var title: String {
        switch mode {
        case .resolution: return .settingsResolution
        case .language: return .settingsLanguage
        case .theme: return .settingsTheme
        }
    }

    private var options: [(title: String, isSelected: Bool, apply: () -> Void)] {
        switch mode {
        case .resolution:
            let current = DeviceStore.shared.state.value.localVideoQuality
            let qualities: [VideoQuality] = [.quality1080P, .quality720P, .quality540P, .quality360P]
            return qualities.map { quality in
                (quality.displayName, quality == current, { DeviceStore.shared.updateVideoQuality(quality) })
            }
        case .language:
            let current = RoomKitResources.language
            let languages: [RoomKitResources.Language] = [.simplifiedChinese, .english]
            return languages.map { language in
                (language.displayName, language == current, { RoomKitResources.setLanguage(language) })
            }
        case .theme:
            let current = RoomKitThemeController.mode
            let modes: [RoomKitThemeController.Mode] = [.system, .light, .dark]
            return modes.map { mode in
                (mode.displayName, mode == current, { RoomKitThemeController.setMode(mode) })
            }
        }
    }

    @objc private func applyTheme() {
        backgroundColor = UIColor.roomKitBgCanvas
        navBar.backgroundColor = .roomKitBgSurface
        navBackIcon.tintColor = UIColor.roomKitFgPrimary
        navTitleLabel.textColor = .roomKitFgPrimary
    }

    private func select(at index: Int) {
        guard rows.indices.contains(index) else { return }
        section.isUserInteractionEnabled = false
        if !rows[index].isChecked {
            options[index].apply()
        }
        for (rowIndex, row) in rows.enumerated() {
            row.isChecked = rowIndex == index
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.onBack?()
        }
    }

    @objc private func handleLanguageChanged() {
        navTitleLabel.text = title
    }
}

extension String {
    fileprivate static var settingsResolution: String { RoomKitResources.localizedString("roomkit.settings.resolution") }
    fileprivate static var settingsLanguage: String { RoomKitResources.localizedString("roomkit.settings.language") }
    fileprivate static var settingsTheme: String { RoomKitResources.localizedString("roomkit.settings.theme") }
}

extension VideoQuality {

    var displayName: String {
        switch self {
        case .quality1080P: return .settingsQuality1080P
        case .quality720P: return .settingsQuality720P
        case .quality540P: return .settingsQuality540P
        case .quality360P: return .settingsQuality360P
        @unknown default: return .settingsQuality720P
        }
    }
}

extension RoomKitResources.Language {

    var displayName: String {
        switch self {
        case .simplifiedChinese: return .settingsLanguageZhHans
        case .english: return .settingsLanguageEn
        }
    }
}

extension RoomKitThemeController.Mode {

    var displayName: String {
        switch self {
        case .system: return .settingsThemeSystem
        case .light: return .settingsThemeLight
        case .dark: return .settingsThemeDark
        }
    }
}

extension String {
    fileprivate static var settingsQuality1080P: String { RoomKitResources.localizedString("roomkit.settings.quality_1080p") }
    fileprivate static var settingsQuality720P: String { RoomKitResources.localizedString("roomkit.settings.quality_720p") }
    fileprivate static var settingsQuality540P: String { RoomKitResources.localizedString("roomkit.settings.quality_540p") }
    fileprivate static var settingsQuality360P: String { RoomKitResources.localizedString("roomkit.settings.quality_360p") }
    fileprivate static var settingsLanguageZhHans: String { RoomKitResources.localizedString("roomkit.settings.language_zh_hans") }
    fileprivate static var settingsLanguageEn: String { RoomKitResources.localizedString("roomkit.settings.language_en") }
    fileprivate static var settingsThemeSystem: String { RoomKitResources.localizedString("roomkit.settings.theme_system") }
    fileprivate static var settingsThemeLight: String { RoomKitResources.localizedString("roomkit.settings.theme_light") }
    fileprivate static var settingsThemeDark: String { RoomKitResources.localizedString("roomkit.settings.theme_dark") }
}

extension RoomSettingsOptionsView {

    @objc private func handleNavBarBack() {
        onBack?()
    }

    @objc private func handleNavBarBackHighlight() {
        navBackButton.alpha = 0.72
    }

    @objc private func handleNavBarBackUnhighlight() {
        navBackButton.alpha = 1
    }
}
