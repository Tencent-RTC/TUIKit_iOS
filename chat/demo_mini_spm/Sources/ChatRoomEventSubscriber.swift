import AtomicXCore
import TUIChatKit
import TUIRoomKit
import UIKit

// 如果需要快速会议功能，需要保留这个文件
internal final class ChatRoomEventSubscriber: NSObject {
    internal static let shared = ChatRoomEventSubscriber()
    private var subscribed = false

    internal func ensureSubscribed() {
        guard !subscribed else { return }
        subscribed = true
        NotificationCenter.default.addObserver(self, selector: #selector(onOpenMeeting(_:)),
                                               name: ChatRoomEventPublisher.openMeetingEvent, object: nil)
    }

    @objc private func onOpenMeeting(_ notification: Notification) {
        guard let host = notification.object as? UIViewController, let data = notification.userInfo,
              let roomID = data[ChatRoomEventPublisher.roomIDKey] as? String, !roomID.isEmpty,
              let behavior = data[ChatRoomEventPublisher.behaviorKey] as? String,
              let provideView = data[ChatRoomEventPublisher.provideViewKey] as? ((() -> UIView) -> Void) else { return }
        let roomBehavior: RoomBehavior
        switch behavior {
        case "createAndJoin":
            var options = CreateRoomOptions()
            options.roomName = data[ChatRoomEventPublisher.titleKey] as? String ?? ""
            roomBehavior = .createAndJoinRoom(options: options)
        case "join", "attachToJoinedRoom": roomBehavior = .join
        default: return
        }
        provideView { makeMeetingView(roomID: roomID, behavior: roomBehavior, host: host) }
    }

    private func makeMeetingView(roomID: String, behavior roomBehavior: RoomBehavior, host: UIViewController) -> UIView {
        let meeting = MeetingView(roomID: roomID, behavior: roomBehavior,
                                  config: RoomConnectConfig(autoEnableMicrophone: true, autoEnableCamera: false, autoEnableSpeaker: true))
        let router = RoomKitChatRouter(host: host)
        meeting.routerContext = router
        objc_setAssociatedObject(meeting, &Self.routerKey, router, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return meeting
    }

    private static var routerKey: UInt8 = 0
}

private final class RoomKitChatRouter: RouterContext {
    private weak var host: UIViewController?

    fileprivate init(host: UIViewController) { self.host = host }

    fileprivate var presenter: UIViewController? { host }

    fileprivate var navigationController: UINavigationController? { host?.navigationController }

    fileprivate func push(_ viewController: UIViewController, animated: Bool) {
        navigationController?.pushViewController(viewController, animated: animated)
    }

    fileprivate func pop(animated: Bool) -> UIViewController? {
        navigationController?.popViewController(animated: animated)
    }

    fileprivate func popToRoot(animated: Bool) -> [UIViewController]? {
        navigationController?.popToRootViewController(animated: animated)
    }

    fileprivate func present(_ viewController: UIViewController, animated: Bool, completion: (() -> Void)?) {
        host?.present(viewController, animated: animated, completion: completion)
    }

    fileprivate func dismiss(animated: Bool, completion: (() -> Void)?) {
        host?.dismiss(animated: animated, completion: completion)
    }
}
