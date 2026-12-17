import UIKit
import SnapKit

final class RoomVideoEffectButton: UIControl {

    var onRequestDismiss: (() -> Void)?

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
            titleLabel.preferredMaxLayoutWidth = menuTitleMaxWidth
            invalidateIntrinsicContentSize()
        }
    }

    private let roomID: String
    private let container = UIStackView()
    private let iconBox = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()

    override var intrinsicContentSize: CGSize {
        let box = showsTitle ? Self.menuIconBoxSize : Self.buttonSize
        guard showsTitle else { return CGSize(width: box, height: box) }
        let width = menuTitleMaxWidth > 0 ? menuTitleMaxWidth : CGFloat.greatestFiniteMagnitude
        let titleSize = titleLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(
            width: max(box, ceil(titleSize.width)),
            height: box + Self.titleSpacing + ceil(titleSize.height)
        )
    }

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

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            transform = isHighlighted ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { applyTheme() }
    }

    private func setupViews() {
        container.isUserInteractionEnabled = false
        iconBox.addSubview(iconView)
        container.addArrangedSubview(iconBox)
        container.addArrangedSubview(titleLabel)
        addSubview(container)
    }

    private func setupConstraints() {
        container.snp.makeConstraints { $0.edges.equalToSuperview() }
        iconBox.snp.makeConstraints { $0.size.equalTo(Self.buttonSize) }
        iconView.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.size.equalTo(20)
        }
    }

    private func setupStyles() {
        iconBox.layer.cornerRadius = Self.buttonSize / 2
        container.axis = .vertical
        container.alignment = .center
        container.spacing = Self.titleSpacing
        iconView.image = RoomKitResources.image(named: "roomkit_icon_virtual_bg")
        iconView.tintColor = UIColor.roomKitFgPrimary
        iconView.contentMode = .scaleAspectFit
        titleLabel.text = .videoEffectTitle
        titleLabel.font = .systemFont(ofSize: 11)
        titleLabel.textColor = UIColor.roomKitFgSecondary
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.preferredMaxLayoutWidth = menuTitleMaxWidth
        titleLabel.isHidden = !showsTitle
        accessibilityLabel = .videoEffectTitle
        applyTheme()
    }

    private func setupBindings() {
        RoomKitThemeController.bind(self) { [weak self] in self?.applyTheme() }
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }
}

extension RoomVideoEffectButton {

    private func applyTheme() {
        iconBox.backgroundColor = UIColor.roomKitBgHover
        iconView.tintColor = UIColor.roomKitFgPrimary
    }

    private func applyTitleVisibility() {
        titleLabel.isHidden = !showsTitle
        titleLabel.preferredMaxLayoutWidth = menuTitleMaxWidth
        let box = showsTitle ? Self.menuIconBoxSize : Self.buttonSize
        iconBox.snp.remakeConstraints { $0.size.equalTo(box) }
        iconBox.layer.cornerRadius = box / 2
        iconView.snp.remakeConstraints {
            $0.center.equalToSuperview()
            $0.size.equalTo(showsTitle ? Self.menuIconSize : Self.iconSize)
        }
        invalidateIntrinsicContentSize()
    }
}

extension RoomVideoEffectButton {

    @objc private func handleTap() {
        onRequestDismiss?()
        guard let routerContext else { return }
        let controller = RoomVideoEffectViewController(roomID: roomID)
        routerContext.push(controller, animated: true)
    }
}

extension String {
    fileprivate static var videoEffectTitle: String { RoomKitResources.localizedString("roomkit.settings.video_effect_title") }
}

private extension RoomVideoEffectButton {
    static let buttonSize: CGFloat = 44
    static let iconSize: CGFloat = 20
    static let menuIconBoxSize: CGFloat = 46
    static let menuIconSize: CGFloat = 21
    static let titleSpacing: CGFloat = 7
}
