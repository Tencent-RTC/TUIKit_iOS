import UIKit
import SnapKit
import Combine
import AtomicXCore

final class CaptionButton: UIControl, MeetingToolBarPopupItem {

    weak var routerContext: RouterContext?
    var showsTitle = false {
        didSet {
            guard oldValue != showsTitle else { return }
            applyTitleVisibility()
        }
    }
    var menuTitleMaxWidth: CGFloat = 0 {
        didSet {
            guard oldValue != menuTitleMaxWidth else { return }
            label.preferredMaxLayoutWidth = menuTitleMaxWidth
            invalidateIntrinsicContentSize()
        }
    }
    var onRequestDismiss: (() -> Void)?
    var onShowTranscriptList: (() -> Void)?

    private let roomID: String
    private let container = UIStackView()
    private let iconBox = UIView()
    private let icon = UIImageView()
    private let label = UILabel()
    private var storeCancellables = Set<AnyCancellable>()
    private var isRunning = false
    private var actionPopup: RoomPopup?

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

    override var intrinsicContentSize: CGSize {
        let box = showsTitle ? Self.menuIconBoxSize : Self.buttonSize
        guard showsTitle else { return CGSize(width: box, height: box) }
        let width = menuTitleMaxWidth > 0 ? menuTitleMaxWidth : CGFloat.greatestFiniteMagnitude
        let titleSize = label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(
            width: max(box, ceil(titleSize.width)),
            height: box + Self.titleSpacing + ceil(titleSize.height)
        )
    }

    func prepareForReuse() {
        storeCancellables.removeAll()
        actionPopup?.dismiss()
    }

    private func setupViews() {
        iconBox.addSubview(icon)
        container.addArrangedSubview(iconBox)
        container.addArrangedSubview(label)
        addSubview(container)
    }

    private func setupConstraints() {
        container.snp.makeConstraints { $0.edges.equalToSuperview() }
        iconBox.snp.makeConstraints { $0.size.equalTo(Self.buttonSize) }
        icon.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.size.equalTo(Self.iconSize)
        }
    }

    private func setupStyles() {
        iconBox.layer.cornerRadius = Self.buttonSize / 2
        iconBox.backgroundColor = .roomKitBgHover
        container.axis = .vertical
        container.alignment = .center
        container.spacing = Self.titleSpacing
        container.isUserInteractionEnabled = false
        icon.contentMode = .scaleAspectFit
        label.text = RoomKitResources.localizedString("roomkit_caption_entry")
        label.font = .systemFont(ofSize: 11)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.preferredMaxLayoutWidth = menuTitleMaxWidth
        label.isHidden = !showsTitle
        accessibilityLabel = label.text
        updateButton()
    }

    private func setupBindings() {
        RoomKitThemeController.bind(self) { [weak self] in self?.applyTheme() }
        addTarget(self, action: #selector(handleClick), for: .touchUpInside)
        AITranscriberStore.create(roomID: roomID).state
            .subscribe(StatePublisherSelector(keyPath: \TranscriberState.isTranscriptionRunning))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] running in
                self?.isRunning = running
                self?.updateButton()
            }
            .store(in: &storeCancellables)
    }

    private func applyTitleVisibility() {
        label.isHidden = !showsTitle
        label.preferredMaxLayoutWidth = menuTitleMaxWidth
        let box = showsTitle ? Self.menuIconBoxSize : Self.buttonSize
        iconBox.snp.remakeConstraints { $0.size.equalTo(box) }
        iconBox.layer.cornerRadius = box / 2
        icon.snp.remakeConstraints {
            $0.center.equalToSuperview()
            $0.size.equalTo(showsTitle ? Self.menuIconSize : Self.iconSize)
        }
        invalidateIntrinsicContentSize()
    }

    private func startTranscription() {
        let store = AITranscriberStore.create(roomID: roomID)
        let config = store.state.value.transcriptionConfig
        store.startTranscription(myLanguage: store.state.value.selfLanguage, config: config) { result in
            if case .failure(let error) = result {
                ErrorLocalized.showError(code: error.code, message: error.message)
            }
        }
    }

    func stopTranscription() {
        AITranscriberStore.create(roomID: roomID).stopTranscription { result in
            if case .failure(let error) = result {
                ErrorLocalized.showError(code: error.code, message: error.message)
            }
        }
    }

    @objc private func applyTheme() {
        updateButton()
    }

    private func updateButton() {
        icon.image = RoomKitResources.image(named: "roomkit_icon_caption")?.withRenderingMode(.alwaysTemplate)
        icon.tintColor = isRunning ? .roomKitAccent : .roomKitFgPrimary
        label.textColor = .roomKitFgSecondary
        if !isRunning { actionPopup?.dismiss() }
    }

    private func showActions() {
        actionPopup?.dismiss()
        let popup = RoomPopup()
        popup.panelBackgroundColor = .clear
        popup.panelBorderWidth = 0
        popup.showsHandleBar = false
        let content = makeActionContent()
        popup.onDismiss = { [weak popup, self] _ in
            self.actionPopup = nil
            popup?.removeFromSuperview()
        }
        popup.contentView.addSubview(content)
        content.snp.makeConstraints { $0.edges.equalToSuperview() }
        actionPopup = popup
        popup.show(in: self)
    }

    private func makeActionContent() -> UIView {
        let viewFull = makeActionButton(
            title: RoomKitResources.localizedString("roomkit_caption_view_full"),
            color: .roomKitFgPrimary,
            action: #selector(openFullTranscript)
        )
        let close = makeActionButton(
            title: RoomKitResources.localizedString("roomkit_caption_close"),
            color: .roomKitDanger,
            action: #selector(closeLiveCaptions)
        )
        let divider = UIView()
        divider.backgroundColor = .roomKitBorder
        divider.snp.makeConstraints { $0.height.equalTo(1) }
        let group = UIStackView(arrangedSubviews: [viewFull, divider, close])
        group.axis = .vertical
        group.backgroundColor = .roomKitBgSurface
        group.layer.cornerRadius = 16
        group.clipsToBounds = true

        let cancel = makeActionButton(
            title: RoomKitResources.localizedString("roomkit.common.cancel"),
            color: .roomKitFgPrimary,
            action: #selector(dismissActions)
        )
        cancel.backgroundColor = .roomKitBgSurface
        cancel.layer.cornerRadius = 16

        let root = UIStackView(arrangedSubviews: [group, cancel])
        root.axis = .vertical
        root.spacing = 6
        root.layoutMargins = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        root.isLayoutMarginsRelativeArrangement = true
        return root
    }

    private func makeActionButton(title: String, color: UIColor, action: Selector) -> UIButton {
        let button = UIButton(type: .custom)
        button.setTitle(title, for: .normal)
        button.setTitleColor(color, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15)
        button.addTarget(self, action: action, for: .touchUpInside)
        button.snp.makeConstraints { $0.height.equalTo(52) }
        return button
    }

    @objc private func handleClick() {
        onRequestDismiss?()
        isRunning ? showActions() : startTranscription()
    }

    @objc private func openFullTranscript() {
        onShowTranscriptList?()
        actionPopup?.dismiss()
    }

    @objc private func closeLiveCaptions() {
        actionPopup?.dismiss()
        stopTranscription()
    }

    @objc private func dismissActions() {
        actionPopup?.dismiss()
    }
}

private extension CaptionButton {
    static let buttonSize: CGFloat = 44
    static let iconSize: CGFloat = 20
    static let menuIconBoxSize: CGFloat = 46
    static let menuIconSize: CGFloat = 21
    static let titleSpacing: CGFloat = 7
}
