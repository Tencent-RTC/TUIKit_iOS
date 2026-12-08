import AtomicXCore
import SnapKit
import UIKit

extension UIStackView {

    func setAvatars(_ users: [RoomUser], size: CGFloat) {
        arrangedSubviews.forEach {
            removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for user in users {
            let avatar = RoomAvatar()
            avatar.text = user.displayName
            avatar.url = user.avatarURL
            avatar.snp.makeConstraints { $0.size.equalTo(size) }
            addArrangedSubview(avatar)
        }
    }
}
