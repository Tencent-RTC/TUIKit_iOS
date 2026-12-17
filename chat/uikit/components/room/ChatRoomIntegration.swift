import AtomicXCore
import UIKit

internal enum ChatRoomIntegration {
    internal static func quickMeetingAction(
        conversationID: String,
        presenter: @escaping () -> UIViewController?
    ) -> MessageInputMenuAction? {
        let peerID = ChatMeetingMessage.peerID(in: conversationID)
        let userID = LoginStore.shared.state.value.loginUserInfo?.userID
        guard ChatUtil.getGroupID(conversationID)?.isEmpty == false || (peerID != nil && peerID != userID) else { return nil }
        ChatRoomModule.ensureRegistered()
        return ChatMeetingCoordinator.shared.menuAction(conversationID: conversationID, presenter: presenter)
    }
}
