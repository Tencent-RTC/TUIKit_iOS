import AtomicXCore
import UIKit

enum CallKitContactLoader {
    static func fetch(
        userIDs: [String],
        success: @escaping ([ContactInfo]) -> Void,
        failure: @escaping (Int, String) -> Void
    ) {
        ContactStore.shared.getContactInfo(userIDList: userIDs, completion: Handler(success: success, failure: failure))
    }

    static func load(userIDs: [String], onProfile: @escaping (String, String?, UIImage?) -> Void) {
        guard !userIDs.isEmpty else { return }
        fetch(userIDs: userIDs, success: { infos in
            for info in infos {
                let nickname = info.nickname
                CallKitAvatarLoader.image(from: info.avatarURL) { image in
                    onProfile(info.userID, nickname, image)
                }
            }
        }, failure: { code, desc in
            CallKitLog.error("getContactInfo failed: code=\(code) desc=\(desc)")
        })
    }

    private final class Handler: GetContactInfoCompletionHandler {
        private let success: ([ContactInfo]) -> Void
        private let failure: (Int, String) -> Void

        init(success: @escaping ([ContactInfo]) -> Void, failure: @escaping (Int, String) -> Void) {
            self.success = success
            self.failure = failure
        }

        func onSuccess(contactInfoList: [ContactInfo]) { success(contactInfoList) }
        func onFailure(code: Int, desc: String) { failure(code, desc) }
    }
}
