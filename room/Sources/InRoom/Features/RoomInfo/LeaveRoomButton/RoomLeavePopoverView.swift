import UIKit
import SnapKit

private final class RoomLeavePopoverButton: UIButton {
    var normalBackground: UIColor = .clear { didSet { updateBackground() } }
    var pressedBackground: UIColor = .clear { didSet { updateBackground() } }

    override var isHighlighted: Bool {
        didSet { updateBackground() }
    }

    private func updateBackground() {
        backgroundColor = isHighlighted ? pressedBackground : normalBackground
    }
}

@MainActor
final class RoomLeavePopoverView {

    var onSelect: ((RoomLeaveRoomButton.Kind) -> Void)?
    var onDismiss: (() -> Void)?

    private let popover: RoomPopover
    private let endItem = RoomLeavePopoverButton(frame: .zero)
    private let leaveItem = RoomLeavePopoverButton(frame: .zero)

    init(anchor: UIView) {
        popover = RoomPopover(anchor: anchor)
        popover.placement = .bottom
        popover.align = .end
        popover.showsArrow = false
        popover.gap = 8
        popover.minWidth = 176

        Self.configure(
            endItem, title: RoomKitResources.localizedString("roomkit.main.leave_end"),
            background: .roomKitDanger, pressed: .roomKitDangerHover, titleColor: .roomKitFgOnDanger
        )
        Self.configure(
            leaveItem, title: RoomKitResources.localizedString("roomkit.main.leave_self"),
            background: .roomKitBgHover, pressed: .roomKitBgPress, titleColor: .roomKitFgPrimary
        )
        RoomKitThemeController.bind(popover.contentView) { [weak self] in self?.applyTheme() }
        if #available(iOS 17.0, *) {
            popover.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (popover: RoomPopover, _) in
                popover.applyTheme()
            }
        }

        let stack = UIStackView(arrangedSubviews: [endItem, leaveItem])
        stack.axis = .vertical
        stack.spacing = 6
        popover.contentView.addSubview(stack)
        stack.snp.makeConstraints {
            $0.edges.equalToSuperview()
            $0.width.greaterThanOrEqualTo(176)
        }

        popover.onClose = { [weak self] in self?.onDismiss?() }
        endItem.addAction(UIAction { [weak self] _ in self?.onSelect?(.endAll) }, for: .touchUpInside)
        leaveItem.addAction(UIAction { [weak self] _ in self?.onSelect?(.leaveSelf) }, for: .touchUpInside)
    }

    static func makeAnimator() -> UIViewPropertyAnimator {
        RoomPopover.makeAnimator()
    }

    private func applyTheme() {
        applyButtonTheme(
            endItem, background: .roomKitDanger, pressed: .roomKitDangerHover, titleColor: .roomKitFgOnDanger
        )
        applyButtonTheme(
            leaveItem, background: .roomKitBgHover, pressed: .roomKitBgPress, titleColor: .roomKitFgPrimary
        )
    }

    private func applyButtonTheme(
        _ button: RoomLeavePopoverButton, background: UIColor, pressed: UIColor, titleColor: UIColor
    ) {
        button.normalBackground = background
        button.pressedBackground = pressed
        button.setTitleColor(titleColor, for: .normal)
    }

    private static func configure(
        _ button: RoomLeavePopoverButton, title: String, background: UIColor, pressed: UIColor, titleColor: UIColor
    ) {
        button.setTitle(title, for: .normal)
        button.setTitleColor(titleColor, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        button.layer.cornerRadius = 12
        button.clipsToBounds = true
        button.snp.makeConstraints { $0.height.equalTo(44) }
        button.normalBackground = background
        button.pressedBackground = pressed
    }
}

extension RoomLeavePopoverView {

    func show(in host: UIView) {
        popover.show(in: host)
    }

    func close(animated: Bool = true, completion: (() -> Void)? = nil) {
        popover.close(animated: animated, completion: completion)
    }
}
