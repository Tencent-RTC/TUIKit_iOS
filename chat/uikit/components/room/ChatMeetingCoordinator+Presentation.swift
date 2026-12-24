import UIKit

extension ChatMeetingCoordinator {
    private static let menuIcon: UIImage = {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28))
        return renderer.image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 17, y: 2))
            path.addLine(to: CGPoint(x: 6, y: 15))
            path.addLine(to: CGPoint(x: 13, y: 15))
            path.addLine(to: CGPoint(x: 11, y: 26))
            path.addLine(to: CGPoint(x: 22, y: 12))
            path.addLine(to: CGPoint(x: 15, y: 12))
            path.close()
            path.lineWidth = 1.6
            path.lineJoinStyle = .round
            TUIChatKitTheme.colors.textColorPrimary.setStroke()
            path.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }()

    internal func menuAction(conversationID: String, presenter: @escaping () -> UIViewController?) -> MessageInputMenuAction {
        MessageInputMenuAction(
            ID: "demo.quickMeeting", title: meetingText("QuickStart"), iconName: "",
            icon: Self.menuIcon,
            onClick: { [weak self] in
                guard let self, let controller = presenter(), controller.presentedViewController == nil else {
                    return
                }
                controller.view.endEditing(true)
                var didConfirm = false
                let panel = BottomOptionSheetPanel(
                    options: [.init(title: meetingText("Start"))],
                    headerMessage: meetingText("ConfirmDescription")
                ) { [weak self, weak controller] _ in
                    guard !didConfirm, let controller else { return }
                    didConfirm = true
                    self?.start(conversationID: conversationID, from: controller)
                }
                panel.modalPresentationStyle = .overFullScreen
                controller.present(panel, animated: false)
            }
        )
    }

    internal func showAnnouncementFailure(_ current: Session) {
        guard session === current, current.announcementFailed, !current.announced,
              UIApplication.shared.applicationState == .active else {
            return
        }
        current.announcementPresentationWork?.cancel()
        var presenter = current.sourceWindow?.rootViewController
        while let presented = presenter?.presentedViewController { presenter = presented }
        if let nav = presenter as? UINavigationController {
            presenter = nav.visibleViewController
        }
        guard let presenter, presenter.viewIfLoaded?.window != nil, !presenter.isBeingDismissed,
              !presenter.isBeingPresented, !(presenter is UIAlertController),
              presenter.presentedViewController == nil else {
            let work = DispatchWorkItem { [weak self, weak current] in
                if let current {
                    self?.showAnnouncementFailure(current)
                }
            }
            current.announcementPresentationWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
            return
        }
        WindowAlertManager.shared.showAlert(
            title: meetingText("InvitationFailed"),
            message: meetingText("MeetingCreated"),
            cancelText: LocalizedChatString("Cancel"),
            confirmText: meetingText("Retry"),
            isMaskDismissible: false,
            onConfirm: { [weak self, weak current] in
                if let current {
                    self?.publishMeetingInvitation(current)
                }
            },
            onCancel: { [weak self, weak current] in
                guard let self, let current, self.session === current, current.navigation == nil else {
                    return
                }
                self.markEnded(current.message)
                self.finishSession(current, ended: false)
            }
        )
        current.announcementFailed = false
        current.announcementPresentationWork?.cancel()
        current.announcementPresentationWork = nil
    }

    internal func minimize() {
        guard let current = session, current.joined, let source = current.sourceWindow,
              let navigation = current.navigation, !navigation.isClosing,
              let startedAt = current.joinedAt else { return }
        let floating = current.floatingView ?? ChatMeetingFloatingView(startedAt: startedAt)
        floating.onRestore = { [weak self] in self?.restore() }
        current.floatingView = floating
        navigation.dismissMeeting(animated: true) { [weak self, weak current, weak source] in
            guard let self, let current, self.session === current, let source else { return }
            floating.frame = source.bounds
            if floating.superview !== source {
                source.addSubview(floating)
            }
            source.bringSubviewToFront(floating)
        }
    }

    internal func restore() {
        guard let current = session, current.joined, showMeetingPage(current) else { return }
        current.floatingView?.removeFromSuperview()
        DispatchQueue.main.async { [weak self, weak current] in
            if let current {
                self?.showAnnouncementFailure(current)
            }
        }
    }

    @discardableResult
    internal func showMeetingPage(_ current: Session) -> Bool {
        guard session === current, let navigation = current.navigation, !navigation.isClosing else { return false }
        if navigation.presentingViewController != nil { return true }
        guard let source = current.sourceWindow, let presenter = meetingPresenter(in: source) else { return false }
        navigation.prepareMeetingPage()
        presenter.present(navigation, animated: false)
        return true
    }

    internal func meetingPresenter(in window: UIWindow) -> UIViewController? {
        guard var presenter = window.rootViewController, !window.isHidden else { return nil }
        while let presented = presenter.presentedViewController { presenter = presented }
        guard presenter.viewIfLoaded?.window === window, !presenter.isBeingPresented,
              !presenter.isBeingDismissed, !(presenter is UIAlertController) else { return nil }
        return presenter
    }

    internal func closeSessionPresentation(_ current: Session, animated: Bool? = nil) {
        current.announcementPresentationWork?.cancel()
        current.announcementPresentationWork = nil
        current.inviteController?.invalidate()
        current.subscriptions.removeAll()
        current.floatingView?.onRestore = nil
        current.floatingView?.removeFromSuperview()
        current.floatingView = nil
        current.navigation?.onMeetingClosed = nil
        current.navigation?.dismissMeeting(animated: animated ?? current.joined)
        current.navigation = nil
    }
}
