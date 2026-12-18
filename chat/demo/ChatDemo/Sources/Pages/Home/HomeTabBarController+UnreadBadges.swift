import AtomicXCore
import TUIChatKit
import Combine
import UIKit

extension HomeTabBarController {
    private static let badgeClearDragThreshold: CGFloat = 48
    private static let badgeTapMaxDistance: CGFloat = 20
    private static let badgeVerticalOffset: CGFloat = 4
    private static let badgePressScale: CGFloat = 1.08
    private static let badgeDragMaxScaleGain: CGFloat = 0.2
    private static let badgeClearEndScale: CGFloat = 0.6
    private static let badgeClearFlyDistanceFactor: CGFloat = 1.5
    private static let badgePressAnimationDuration: TimeInterval = 0.12
    private static let badgeDragAnimationDuration: TimeInterval = 0.18
    private static let maximumDisplayedUnreadCount = 99

    internal func configureUnreadBadges() {
        customTabBar.clipsToBounds = false
        messageUnreadBadge.isHidden = true
        customTabBar.addSubview(messageUnreadBadge)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleMessageBadgePan(_:)))
        pan.delegate = self
        messageUnreadBadge.addGestureRecognizer(pan)
        // 原地轻点时 pan 不会进入 began/ended，必须单独用 tap 手势接住，
        // 否则角标热区会吞掉这次点击，tab 无法切换
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleMessageBadgeTap(_:)))
        tap.delegate = self
        messageUnreadBadge.addGestureRecognizer(tap)
        contactsUnreadBadge.isHidden = true
        contactsUnreadBadge.isUserInteractionEnabled = false
        customTabBar.addSubview(contactsUnreadBadge)
    }

    internal func observeMessageUnreadCount() {
        var isAwaitingFirstRealValue = displayedMessageUnreadCount > 0
        if isAwaitingFirstRealValue {
            updateMessageUnreadBadge(unreadCount: displayedMessageUnreadCount)
        }
        conversationListStore.state
            .subscribe(StatePublisherSelector(keyPath: \ConversationListState.totalUnreadCount))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] unreadCount in
                if isAwaitingFirstRealValue {
                    isAwaitingFirstRealValue = false
                    if unreadCount <= 0 { return }
                }
                self?.updateMessageUnreadBadge(unreadCount: Int(unreadCount))
            }
            .store(in: &cancellables)
    }

    internal func observeContactApplicationUnreadCounts() {
        ContactStore.shared.loadFriendApplications(completion: nil)
        GroupStore.shared.loadApplications(completion: nil)
        ContactStore.shared.state
            .subscribe(StatePublisherSelector(keyPath: \ContactState.friendApplicationUnreadCount))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] count in
                self?.friendApplicationUnreadCount = count
                self?.updateContactsBadge()
            }
            .store(in: &cancellables)
        GroupStore.shared.state
            .subscribe(StatePublisherSelector(keyPath: \GroupState.unreadApplicationCount))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] count in
                self?.groupApplicationUnreadCount = count
                self?.updateContactsBadge()
            }
            .store(in: &cancellables)
    }

    internal func updateUnreadBadgePositions() {
        if !isDraggingMessageBadge, !isClearingMessageBadge {
            updateMessageBadgePosition()
        }
        updateContactsBadgePosition()
    }

    internal func refreshUnreadBadgesAfterTabLayout() {
        customTabBar.setNeedsLayout()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isViewLoaded else { return }
            self.customTabBar.layoutIfNeeded()
            self.updateUnreadBadgePositions()
        }
    }

    private func updateMessageUnreadBadge(unreadCount: Int) {
        if unreadCount <= 0 {
            guard !isDraggingMessageBadge else { return }
            displayedMessageUnreadCount = 0
            UIView.performWithoutAnimation { messageUnreadBadge.clearContent() }
            return
        }
        displayedMessageUnreadCount = unreadCount
        guard !isDraggingMessageBadge, !isClearingMessageBadge else { return }
        UIView.performWithoutAnimation {
            messageUnreadBadge.setText(Self.unreadBadgeText(unreadCount))
            messageUnreadBadge.transform = .identity
            messageUnreadBadge.alpha = 1
        }
        updateMessageBadgePosition()
    }

    private func updateContactsBadge() {
        let count = friendApplicationUnreadCount + groupApplicationUnreadCount
        contactsNavigationController?.tabBarItem.badgeValue = nil
        guard count > 0 else {
            UIView.performWithoutAnimation { contactsUnreadBadge.clearContent() }
            return
        }
        UIView.performWithoutAnimation {
            contactsUnreadBadge.setText(Self.unreadBadgeText(count))
        }
        updateContactsBadgePosition()
    }

    private static func unreadBadgeText(_ count: Int) -> String {
        return count > maximumDisplayedUnreadCount ? "99+" : "\(count)"
    }

    private func updateMessageBadgePosition() {
        positionBadge(messageUnreadBadge, tabIndex: Self.chatsTabIndex)
    }

    private func updateContactsBadgePosition() {
        positionBadge(contactsUnreadBadge, tabIndex: Self.contactsTabIndex)
    }

    private var isTabBarVisible: Bool {
        guard !customTabBar.isHidden, customTabBar.alpha > 0, customTabBar.window != nil else { return false }
        return view.bounds.intersects(customTabBar.convert(customTabBar.bounds, to: view))
    }

    private func positionBadge(_ badge: TabUnreadBadgeView, tabIndex: Int) {
        guard badge.hasContent, customTabBar.bounds.width > 0, customTabBar.bounds.height > 0 else {
            badge.isHidden = true
            return
        }
        guard isTabBarVisible else { return }
        guard let anchorFrame = customTabBar.iconFrame(at: tabIndex, in: customTabBar) else {
            badge.isHidden = true
            return
        }
        let isRTL = customTabBar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let badgeCenterX = isRTL ? anchorFrame.minX : anchorFrame.maxX
        let centerY = anchorFrame.minY + Self.badgeVerticalOffset
        let contentSize = badge.contentSize
        let halfWidth = max(contentSize.width / 2, 1)
        let halfHeight = max(contentSize.height / 2, 1)
        let bounds = customTabBar.bounds
        let center = CGPoint(
            x: min(max(badgeCenterX, halfWidth), max(bounds.maxX - halfWidth, halfWidth)),
            y: min(max(centerY, halfHeight), max(bounds.maxY - halfHeight, halfHeight))
        )
        UIView.performWithoutAnimation {
            badge.isHidden = false
            customTabBar.bringSubviewToFront(badge)
            badge.center = center
        }
    }

    @objc private func handleMessageBadgeTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended else { return }
        selectedIndex = Self.chatsTabIndex
        customTabBar.setSelectedIndex(selectedIndex)
    }

    @objc private func handleMessageBadgePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            isDraggingMessageBadge = true
            messageUnreadBadge.layer.removeAllAnimations()
            UIView.animate(withDuration: Self.badgePressAnimationDuration) {
                self.messageUnreadBadge.transform = CGAffineTransform(scaleX: Self.badgePressScale, y: Self.badgePressScale)
            }
        case .changed:
            updateMessageBadgeDrag(translation: gesture.translation(in: customTabBar))
        case .ended:
            finishMessageBadgeDrag(translation: gesture.translation(in: customTabBar))
        case .cancelled, .failed:
            isDraggingMessageBadge = false
            resetMessageBadgeDrag()
        default:
            break
        }
    }

    private func updateMessageBadgeDrag(translation: CGPoint) {
        let dragUpDistance = max(0, -translation.y)
        let progress = min(dragUpDistance / Self.badgeClearDragThreshold, 1)
        let scale = 1 + progress * Self.badgeDragMaxScaleGain
        messageUnreadBadge.transform = CGAffineTransform(translationX: translation.x, y: -dragUpDistance)
            .scaledBy(x: scale, y: scale)
    }

    private func finishMessageBadgeDrag(translation: CGPoint) {
        isDraggingMessageBadge = false
        if -translation.y >= Self.badgeClearDragThreshold {
            clearAllUnreadByBadgeDrag()
        } else if abs(translation.x) < Self.badgeTapMaxDistance,
                  abs(translation.y) < Self.badgeTapMaxDistance {
            resetMessageBadgeDrag()
            selectedIndex = Self.chatsTabIndex
            customTabBar.setSelectedIndex(selectedIndex)
        } else {
            resetMessageBadgeDrag()
        }
    }

    private func resetMessageBadgeDrag() {
        isClearingMessageBadge = false
        messageUnreadBadge.layer.removeAllAnimations()
        UIView.animate(withDuration: Self.badgeDragAnimationDuration) {
            self.messageUnreadBadge.transform = .identity
            self.messageUnreadBadge.alpha = 1
        }
    }

    private func clearAllUnreadByBadgeDrag() {
        isClearingMessageBadge = true
        let flyDistance = Self.badgeClearDragThreshold * Self.badgeClearFlyDistanceFactor
        UIView.animate(withDuration: Self.badgeDragAnimationDuration, animations: {
            self.messageUnreadBadge.transform = CGAffineTransform(translationX: 0, y: -flyDistance)
                .scaledBy(x: Self.badgeClearEndScale, y: Self.badgeClearEndScale)
            self.messageUnreadBadge.alpha = 0
        }) { _ in
            self.messageUnreadBadge.isHidden = true
            self.messageUnreadBadge.transform = .identity
            self.messageUnreadBadge.alpha = 1
        }
        ConversationUnreadClearer.clearAllUnread(store: conversationListStore) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success:
                    self.messageUnreadBadge.clearContent()
                    self.isClearingMessageBadge = false
                    WindowToastManager.shared.success(LocalizedDemoString("ClearAllUnreadSuccess"))
                case .failure:
                    self.messageUnreadBadge.isHidden = false
                    self.resetMessageBadgeDrag()
                }
            }
        }
    }
}

extension HomeTabBarController: UIGestureRecognizerDelegate {
    internal func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

internal final class TabUnreadBadgeView: UIView {
    private static let bubbleHeight: CGFloat = 16
    private static let bubbleMinWidth: CGFloat = 16
    private static let bubbleTextHorizontalPadding: CGFloat = 5
    private static let textFontSize: CGFloat = 10
    private static let touchAreaSize: CGFloat = 44
    private static let touchSlop: CGFloat = 6
    private let bubbleView = UIView()
    private let textLabel = UILabel()

    internal override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: TabUnreadBadgeView.touchAreaSize, height: TabUnreadBadgeView.touchAreaSize))
        bubbleView.backgroundColor = ThemeState.shared.colors.textColorError
        bubbleView.layer.cornerRadius = Self.bubbleHeight / 2
        bubbleView.layer.masksToBounds = true
        textLabel.textColor = .white
        textLabel.font = UIFont.systemFont(ofSize: Self.textFontSize, weight: .medium)
        textLabel.textAlignment = .center
        addSubview(bubbleView)
        bubbleView.addSubview(textLabel)
    }

    internal required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    internal override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0 else { return nil }
        let hotFrame = bubbleView.frame.insetBy(dx: -Self.touchSlop, dy: -Self.touchSlop)
        guard hotFrame.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }

    internal private(set) var hasContent = false
    internal var hasAnchoredPosition = false

    internal var contentSize: CGSize { bubbleView.bounds.size }

    internal func setText(_ text: String) {
        textLabel.text = text
        textLabel.sizeToFit()
        let bubbleWidth = max(Self.bubbleMinWidth, textLabel.bounds.width + Self.bubbleTextHorizontalPadding * 2)
        bubbleView.frame = CGRect(
            x: (bounds.width - bubbleWidth) / 2,
            y: (bounds.height - Self.bubbleHeight) / 2,
            width: bubbleWidth,
            height: Self.bubbleHeight
        )
        textLabel.frame = bubbleView.bounds
        hasContent = true
        isHidden = false
    }

    internal func clearContent() {
        hasContent = false
        isHidden = true
    }
}
