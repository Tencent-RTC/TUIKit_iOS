import SnapKit
import UIKit

enum CallAccessNavigation {
    static func configure(_ viewController: UIViewController, title: String, backAction: Selector? = nil) {
        viewController.title = title
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = CallAccessTheme.pageBackground
        appearance.shadowColor = nil
        appearance.titleTextAttributes = [
            .font: UIFont.systemFont(ofSize: 17, weight: .semibold),
            .foregroundColor: UIColor(hex: 0x181A1C),
        ]
        viewController.navigationItem.standardAppearance = appearance
        viewController.navigationItem.scrollEdgeAppearance = appearance
        viewController.navigationItem.hidesBackButton = true
        guard let backAction else {
            viewController.navigationItem.leftBarButtonItem = nil
            return
        }

        let button = UIButton(type: .system)
        button.backgroundColor = .white
        button.layer.cornerRadius = 16
        button.tintColor = CallAccessTheme.brand
        button.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        button.accessibilityLabel = "Back"
        button.addTarget(viewController, action: backAction, for: .touchUpInside)
        button.snp.makeConstraints { make in make.size.equalTo(32) }
        viewController.navigationItem.leftBarButtonItem = UIBarButtonItem(customView: button)
    }
}
