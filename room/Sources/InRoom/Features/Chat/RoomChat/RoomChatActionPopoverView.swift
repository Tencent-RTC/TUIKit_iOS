import UIKit
import SnapKit

struct RoomChatPopoverAction {
    let title: String
    let icon: String
    let isDestructive: Bool
    let handler: () -> Void
}

final class RoomChatActionPopoverView {

    var onDismiss: (() -> Void)?

    private let popover: RoomPopover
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
        let buttons = actions.map { makeButton(action: $0) }
        buttons.forEach { $0.snp.makeConstraints { $0.width.equalTo(itemWidth) } }
        let stack = UIStackView(arrangedSubviews: buttons)
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 0
        popover.contentView.addSubview(stack)
        stack.snp.makeConstraints { $0.edges.equalToSuperview() }
        popover.onClose = { [weak self] in self?.close() }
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

    private func makeButton(action: RoomChatPopoverAction) -> UIButton {
        let button = UIButton(type: .custom)
        let color: UIColor = action.isDestructive ? .roomKitDanger : .roomKitFgPrimary
        button.accessibilityLabel = action.title
        button.setBackgroundImage(.solid(.roomKitBgPress), for: .highlighted)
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
