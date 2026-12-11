import UIKit
import SnapKit

struct RoomChatPopoverAction {
    let title: String
    let icon: String
    let isDestructive: Bool
    let handler: () -> Void
}

private final class RoomChatPopoverButton: UIButton {
    var pressedBackground: UIColor = .clear { didSet { updateBackground() } }

    override var isHighlighted: Bool {
        didSet { updateBackground() }
    }

    private func updateBackground() {
        backgroundColor = isHighlighted ? pressedBackground : .clear
    }
}

@MainActor
final class RoomChatActionPopoverView {

    var onDismiss: (() -> Void)?

    private let popover: RoomPopover
    private var actionButtons: [RoomChatPopoverButton] = []
    private var actionContent: [(color: UIColor, imageView: UIImageView, titleLabel: UILabel)] = []
    private var isDismissed = false

    init(anchor: UIView, actions: [RoomChatPopoverAction]) {
        popover = RoomPopover(anchor: anchor)
        popover.placement = .top
        popover.align = .center
        popover.showsArrow = true
        popover.gap = 8
        popover.minWidth = 0
        popover.contentInset = UIEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)

        let itemWidth = actions.map { contentWidth(for: $0) }.max() ?? 0
        actionButtons = actions.map { makeButton(action: $0) }
        actionButtons.forEach { $0.snp.makeConstraints { $0.width.equalTo(itemWidth) } }
        let stack = UIStackView(arrangedSubviews: actionButtons)
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 0
        popover.contentView.addSubview(stack)
        stack.snp.makeConstraints { $0.edges.equalToSuperview() }
        popover.onClose = { [weak self] in self?.close() }
        RoomKitThemeController.bind(popover.contentView) { [weak self] in self?.applyTheme() }
        if #available(iOS 17.0, *) {
            popover.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (popover: RoomPopover, _) in
                popover.applyTheme()
            }
        }
    }

    private func applyTheme() {
        actionButtons.forEach { $0.pressedBackground = .roomKitBgPress }
        actionContent.forEach { content in
            content.imageView.tintColor = content.color
            content.titleLabel.textColor = content.color
        }
    }

    func show(in host: UIView) {
        popover.show(in: host)
    }

    func close(animated: Bool = true) {
        guard !isDismissed else { return }
        isDismissed = true
        popover.close(animated: animated)
        onDismiss?()
    }

    private func contentWidth(for action: RoomChatPopoverAction) -> CGFloat {
        let font = UIFont.systemFont(ofSize: 13, weight: .regular)
        let titleWidth = (action.title as NSString).size(withAttributes: [.font: font]).width
        return 16 + 6 + ceil(titleWidth) + 16
    }

    private func makeButton(action: RoomChatPopoverAction) -> RoomChatPopoverButton {
        let button = RoomChatPopoverButton(frame: .zero)
        let color: UIColor = action.isDestructive ? .roomKitDanger : .roomKitFgPrimary
        button.accessibilityLabel = action.title
        button.pressedBackground = .roomKitBgPress
        button.snp.makeConstraints { $0.height.equalTo(32) }

        let imageView = UIImageView(
            image: RoomKitResources.image(named: action.icon)?.withRenderingMode(.alwaysTemplate)
        )
        imageView.tintColor = color
        imageView.contentMode = .scaleAspectFit
        imageView.snp.makeConstraints { $0.size.equalTo(16) }

        let titleLabel = UILabel()
        titleLabel.text = action.title
        titleLabel.textColor = color
        titleLabel.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byClipping
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        actionContent.append((color, imageView, titleLabel))

        let contentStack = UIStackView(arrangedSubviews: [imageView, titleLabel])
        contentStack.axis = .horizontal
        contentStack.alignment = .center
        contentStack.spacing = 6
        contentStack.isUserInteractionEnabled = false
        contentStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.addSubview(contentStack)
        contentStack.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.leading.greaterThanOrEqualToSuperview().offset(8)
            $0.trailing.lessThanOrEqualToSuperview().offset(-8)
        }
        button.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                self.close()
                action.handler()
            },
            for: .touchUpInside
        )
        return button
    }
}
