import UIKit

public enum ChatRoomModule {
    private static let visibleChatPages = NSHashTable<UIViewController>.weakObjects()

    internal static func ensureRegistered() {
        ChatMeetingCoordinator.shared.register()
    }

    internal static func chatPageDidAppear(_ page: UIViewController) {
        ensureRegistered()
        visibleChatPages.add(page)
        DispatchQueue.main.async {
            ChatMeetingCoordinator.shared.resumeIncomingInvitation()
        }
    }

    internal static func chatPageWillDisappear(_ page: UIViewController) {
        visibleChatPages.remove(page)
    }

    internal static func canPresentInvitation(in window: UIWindow) -> Bool {
        visibleChatPages.allObjects.contains { $0.viewIfLoaded?.window === window && $0.viewIfLoaded?.isHidden == false }
    }

    @discardableResult
    public static func handleNotificationClick(_ ext: String, accountID: String? = nil) -> Bool {
        guard let invitation = ChatMeetingPushInvitation.decode(ext) else { return false }
        DispatchQueue.main.async {
            ensureRegistered()
            ChatMeetingCoordinator.shared.openPushInvitation(invitation, accountID: accountID)
        }
        return true
    }

    public static func prepareForLogout(completion: @escaping (Bool) -> Void) {
        guard ChatMeetingCoordinator.shared.isRegistered else { completion(true); return }
        ChatMeetingCoordinator.shared.prepareForLogout(completion: completion)
    }
}
