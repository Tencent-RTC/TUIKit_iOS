import UIKit
import SnapKit
import Combine
import AtomicXCore

final class TranscriptSettingsView: UIView {

    private let roomID: String
    private var sourceLanguage: SourceLanguage?
    private var pendingSourceLanguage: SourceLanguage?
    private var pendingTranslationEnabled: Bool?
    private var languageRows: [(row: UIControl, label: UILabel, check: UIImageView)] = []
    private let languages: [SourceLanguage] = [.chinese, .english, .japanese, .korean]
    private var storeCancellables = Set<AnyCancellable>()
    private let mainContent = UIStackView()
    private let languageContent = UIStackView()
    private let languagesContent = UIStackView()
    private lazy var sourceRow = makeRow(title: "roomkit_caption_source_language")
    private let sourceValue = UILabel()
    private let translationSwitch = UISwitch()
    private lazy var translationRow = makeRow(title: "roomkit_caption_show_bilingual", showsArrow: false)
    private let root = UIStackView()
    private lazy var backButton = makeRow(
        title: "roomkit_caption_source_language",
        icon: "roomkit_icon_back",
        height: 36,
        showsArrow: false
    )

    init(roomID: String) {
        self.roomID = roomID
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        let titleLabel = UILabel()
        titleLabel.text = RoomKitResources.localizedString("roomkit_caption_settings")
        titleLabel.textColor = .roomKitFgPrimary
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        let header = UIStackView(arrangedSubviews: [titleLabel])
        header.layoutMargins = UIEdgeInsets(top: 4, left: 16, bottom: 10, right: 16)
        header.isLayoutMarginsRelativeArrangement = true

        mainContent.axis = .vertical
        mainContent.spacing = 0
        mainContent.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: 16, right: 16)
        mainContent.isLayoutMarginsRelativeArrangement = true
        translationSwitch.onTintColor = .roomKitAccent
        translationRow.addSubview(translationSwitch)
        sourceRow.addSubview(sourceValue)
        mainContent.addArrangedSubview(sourceRow)
        mainContent.addArrangedSubview(makeDivider())
        mainContent.addArrangedSubview(translationRow)

        languageContent.axis = .vertical
        languageContent.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: 16, right: 16)
        languageContent.isLayoutMarginsRelativeArrangement = true
        languagesContent.axis = .vertical
        languagesContent.spacing = 0
        languageContent.addArrangedSubview(backButton)
        let languageDivider = makeDivider()
        languageContent.addArrangedSubview(languageDivider)
        languageContent.setCustomSpacing(2, after: backButton)
        languageContent.addArrangedSubview(languagesContent)
        buildLanguageRows()

        root.addArrangedSubview(header)
        root.addArrangedSubview(mainContent)
        root.addArrangedSubview(languageContent)
        root.axis = .vertical
        addSubview(root)

        showMain()
    }

    private func setupConstraints() {
        translationSwitch.snp.makeConstraints { $0.centerY.trailing.equalToSuperview() }
        sourceValue.snp.makeConstraints { $0.centerY.equalToSuperview(); $0.trailing.equalToSuperview().offset(-18) }
        root.snp.makeConstraints {
            $0.top.leading.trailing.equalToSuperview()
            $0.bottom.lessThanOrEqualToSuperview()
        }
    }

    private func setupStyles() {
        sourceValue.textColor = .roomKitFgSecondary
        sourceValue.font = .systemFont(ofSize: 13)
    }

    private func setupBindings() {
        RoomKitThemeController.bind(self) { [weak self] in self?.applyTheme() }
        sourceRow.addTarget(self, action: #selector(showLanguages), for: .touchUpInside)
        translationSwitch.addTarget(self, action: #selector(updateTranslationEnabled(_:)), for: .valueChanged)
        backButton.addTarget(self, action: #selector(showMain), for: .touchUpInside)
        languageRows.forEach {
            $0.row.addTarget(self, action: #selector(selectLanguage(_:)), for: .touchUpInside)
        }
        let state = AITranscriberStore.create(roomID: roomID).state
        state.$value
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self else { return }
                let storeLanguage = state.selfLanguage
                if let pendingLanguage = self.pendingSourceLanguage {
                    if storeLanguage == pendingLanguage {
                        self.pendingSourceLanguage = nil
                    }
                    self.sourceLanguage = pendingLanguage
                    self.updateLanguageRows(selectedLanguage: pendingLanguage)
                } else {
                    self.sourceLanguage = storeLanguage
                    self.updateLanguageRows(selectedLanguage: storeLanguage)
                }
                let enabled = state.transcriptionConfig.enableTranslation
                if let pendingEnabled = self.pendingTranslationEnabled {
                    if enabled == pendingEnabled {
                        self.pendingTranslationEnabled = nil
                    }
                } else if self.translationSwitch.isOn != enabled {
                    self.translationSwitch.setOn(enabled, animated: false)
                }
            }
            .store(in: &storeCancellables)
    }

    private func buildLanguageRows() {
        for (index, language) in languages.enumerated() {
            let row = UIControl()
            row.tag = index
            row.backgroundColor = .roomKitBgSurface
            let label = UILabel()
            label.text = languageLabel(language)
            label.textColor = .roomKitFgPrimary
            label.font = .systemFont(ofSize: 13)
            label.isUserInteractionEnabled = false
            let check = UIImageView(
                image: RoomKitResources.image(named: "roomkit_icon_check_accent")
            )
            check.contentMode = .scaleAspectFit
            check.isUserInteractionEnabled = false
            check.isHidden = true
            row.addSubview(label)
            row.addSubview(check)
            label.snp.makeConstraints { $0.leading.equalToSuperview().offset(2); $0.centerY.equalToSuperview() }
            check.snp.makeConstraints {
                $0.trailing.equalToSuperview().offset(-2)
                $0.centerY.equalToSuperview()
                $0.size.equalTo(13)
            }
            row.snp.makeConstraints { $0.height.equalTo(40) }
            languagesContent.addArrangedSubview(row)
            languageRows.append((row, label, check))
        }
    }

    @objc private func applyTheme() {
        updateLanguageRows(selectedLanguage: sourceLanguage)
    }

    private func updateLanguageRows(selectedLanguage: SourceLanguage?) {
        let effectiveLanguage = selectedLanguage ?? .english
        let selectedIndex = languages.firstIndex(of: effectiveLanguage)
        sourceValue.text = languageLabel(effectiveLanguage)
        languageRows.forEach {
            let selected = $0.row.tag == selectedIndex
            $0.label.textColor = selected ? .roomKitAccent : .roomKitFgPrimary
            $0.label.font = .systemFont(ofSize: 13, weight: selected ? .semibold : .regular)
            $0.check.isHidden = !selected
        }
    }

    private func updateSourceLanguage(_ language: SourceLanguage) {
        pendingSourceLanguage = language
        sourceLanguage = language
        updateLanguageRows(selectedLanguage: language)
        showMain()
        let store = AITranscriberStore.create(roomID: roomID)
        let config = store.state.value.transcriptionConfig
        store.updateTranscription(myLanguage: language, config: config) { [weak self] result in
            guard case .failure(let error) = result else { return }
            DispatchQueue.main.async {
                if self?.pendingSourceLanguage == language {
                    self?.pendingSourceLanguage = nil
                    let actualLanguage = store.state.value.selfLanguage
                    self?.sourceLanguage = actualLanguage
                    self?.updateLanguageRows(selectedLanguage: actualLanguage)
                }
                ErrorLocalized.showError(code: error.code, message: error.message)
            }
        }
    }

    @objc private func updateTranslationEnabled(_ sender: UISwitch) {
        let enabled = sender.isOn
        pendingTranslationEnabled = enabled
        let store = AITranscriberStore.create(roomID: roomID)
        let language = store.state.value.selfLanguage
        let config = TranscriptionConfig(enableTranslation: enabled)
        store.updateTranscription(myLanguage: language, config: config) { [weak self] result in
            guard case .failure(let error) = result else { return }
            DispatchQueue.main.async {
                if self?.pendingTranslationEnabled == enabled {
                    self?.pendingTranslationEnabled = nil
                    let actualEnabled = store.state.value.transcriptionConfig.enableTranslation
                    if self?.translationSwitch.isOn != actualEnabled {
                        self?.translationSwitch.setOn(actualEnabled, animated: false)
                    }
                }
                ErrorLocalized.showError(code: error.code, message: error.message)
            }
        }
    }

    @objc private func showLanguages() {
        mainContent.isHidden = true
        languageContent.isHidden = false
    }

    @objc private func showMain() {
        mainContent.isHidden = false
        languageContent.isHidden = true
    }

    @objc private func selectLanguage(_ sender: UIControl) {
        updateSourceLanguage(languages[sender.tag])
    }

    private func languageLabel(_ language: SourceLanguage) -> String {
        switch language {
        case .chinese: return RoomKitResources.localizedString("roomkit_caption_language_zh")
        case .english: return RoomKitResources.localizedString("roomkit_caption_language_en")
        case .japanese: return RoomKitResources.localizedString("roomkit_caption_language_ja")
        case .korean: return RoomKitResources.localizedString("roomkit_caption_language_ko")
        default: return ""
        }
    }

    private func makeRow(
        title: String,
        icon: String? = nil,
        height: CGFloat = 48,
        showsArrow: Bool = true
    ) -> UIControl {
        let row = UIControl()
        row.backgroundColor = .roomKitBgSurface
        row.snp.makeConstraints { $0.height.equalTo(height) }
        let label = UILabel()
        label.text = RoomKitResources.localizedString(title)
        label.textColor = .roomKitFgPrimary
        let usesBackStyle = icon != nil
        label.font = .systemFont(ofSize: usesBackStyle ? 13 : 15, weight: usesBackStyle ? .semibold : .regular)
        label.isUserInteractionEnabled = false
        row.addSubview(label)
        if let icon {
            let image = UIImageView(image: RoomKitResources.image(named:icon)?.withRenderingMode(.alwaysTemplate))
            image.tintColor = .roomKitFgPrimary
            image.isUserInteractionEnabled = false
            row.addSubview(image)
            image.snp.makeConstraints {
                $0.leading.equalToSuperview().offset(2)
                $0.centerY.equalToSuperview()
                $0.size.equalTo(13)
            }
            label.snp.makeConstraints { $0.leading.equalTo(image.snp.trailing).offset(6); $0.centerY.equalToSuperview() }
        } else {
            label.snp.makeConstraints { $0.leading.equalToSuperview(); $0.centerY.equalToSuperview() }
        }
        if showsArrow {
            let arrow = UIImageView(image: RoomKitResources.image(named:"roomkit_icon_chevron_right")?.withRenderingMode(.alwaysTemplate))
            arrow.tintColor = .roomKitFgTertiary
            arrow.contentMode = .scaleAspectFit
            arrow.isUserInteractionEnabled = false
            row.addSubview(arrow)
            arrow.snp.makeConstraints { $0.trailing.equalToSuperview(); $0.centerY.equalToSuperview(); $0.size.equalTo(16) }
        }
        return row
    }

    private func makeDivider() -> UIView {
        let divider = UIView()
        divider.backgroundColor = .roomKitBorder
        divider.snp.makeConstraints { $0.height.equalTo(1) }
        return divider
    }

    private func makeDot() -> UIView {
        let dot = UIView()
        dot.backgroundColor = .roomKitAccent
        dot.layer.cornerRadius = 4
        return dot
    }
}
