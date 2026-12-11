import UIKit
import SnapKit

final class RoomNavigationBar: UIView {

    var title: String? {
        get { titleLabel.text }
        set { titleLabel.text = newValue }
    }

    let backButton = UIButton(type: .custom)
    let moreButton = UIButton(type: .custom)
    private let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .roomKitBgSurface
        titleLabel.font = .systemFont(ofSize: 17, weight: .medium)
        titleLabel.textColor = .roomKitFgPrimary
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        backButton.setImage(RoomKitResources.image(named: "roomkit_icon_back"), for: .normal)
        let moreIcon = RoomKitResources.image(named: "roomkit_icon_more")?.withRenderingMode(.alwaysTemplate)
        moreButton.setImage(moreIcon, for: .normal)
        moreButton.tintColor = .roomKitFgSecondary
        moreButton.isHidden = true
        addSubview(backButton)
        addSubview(titleLabel)
        addSubview(moreButton)
        backButton.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(8)
            $0.centerY.equalTo(safeAreaLayoutGuide.snp.top).offset(26)
            $0.size.equalTo(40)
        }
        moreButton.snp.makeConstraints {
            $0.trailing.equalToSuperview().offset(-16)
            $0.centerY.equalTo(safeAreaLayoutGuide.snp.top).offset(26)
            $0.size.equalTo(32)
        }
        titleLabel.snp.makeConstraints {
            $0.centerX.equalToSuperview()
            $0.centerY.equalTo(safeAreaLayoutGuide.snp.top).offset(26)
            $0.leading.greaterThanOrEqualTo(backButton.snp.trailing).offset(8)
            $0.trailing.lessThanOrEqualTo(moreButton.snp.leading).offset(-8)
        }
        RoomKitThemeController.bind(self) { [weak self] in self?.applyTheme() }
        applyTheme()
    }

    private func applyTheme() {
        backgroundColor = .roomKitBgSurface
        titleLabel.textColor = .roomKitFgPrimary
        backButton.tintColor = .roomKitFgPrimary
        moreButton.tintColor = .roomKitFgSecondary
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        guard superview != nil else { return }
        snp.makeConstraints {
            $0.top.leading.trailing.equalToSuperview()
            $0.bottom.equalTo(safeAreaLayoutGuide.snp.top).offset(52)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
