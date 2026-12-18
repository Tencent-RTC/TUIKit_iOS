import AtomicXCore
import TUIChatKit
import Combine
import UIKit

final class DemoLanguageManager {
    static let shared = DemoLanguageManager()

    static let languageDidChangeNotification = Notification.Name("DemoLanguageDidChangeNotification")

    private(set) var currentLanguage: String

    let supportedLanguages: [(code: String, nativeName: String)] = [
        ("en", "English"),
        ("zh-Hans", "简体中文"),
        ("zh-Hant", "繁體中文"),
        ("ar", "العربية")
    ]

    var isRTL: Bool {
        ["ar", "he", "fa", "ur"].contains(currentLanguage)
    }

    var semanticContentAttribute: UISemanticContentAttribute {
        isRTL ? .forceRightToLeft : .forceLeftToRight
    }

    func applyLayoutDirection(to window: UIWindow?) {
        UIView.appearance().semanticContentAttribute = semanticContentAttribute
        window?.semanticContentAttribute = semanticContentAttribute
    }

    func setLanguage(_ code: String) {
        guard code != currentLanguage else { return }
        currentLanguage = code
        LanguageHelper.saveLanguage(code)
        NotificationCenter.default.post(name: Self.languageDidChangeNotification, object: nil)
    }

    func currentLanguageName() -> String {
        supportedLanguages.first(where: { $0.code == currentLanguage })?.nativeName ?? "English"
    }

    private init() {
        currentLanguage = LanguageHelper.getCurrentLanguage()
    }
}

final class RootViewController: UIViewController {
    private var currentChild: UIViewController?
    private var isVisible = false

    private var cancellables = Set<AnyCancellable>()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = TUIChatKitTheme.colors.bgColorOperate
        applyLayoutDirection()
        bindLoginStatus()
        bindLanguageChange()
        bindPrimaryColorChange()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isVisible = true
        applyLayoutDirection()
        ThemeState.shared.refreshSystemAppearance()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isVisible = false
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) else { return }
        ThemeState.shared.refreshSystemAppearance()
    }

    private func bindLoginStatus() {
        let initial = LoginStore.shared.state.value.loginStatus
        switchRoot(for: initial)
        LoginStore.shared.state
            .subscribe(StatePublisherSelector(keyPath: \LoginState.loginStatus))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.switchRoot(for: status)
            }
            .store(in: &cancellables)
    }

    private func bindLanguageChange() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLanguageDidChange),
            name: DemoLanguageManager.languageDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAutoLoginDidFail),
            name: AutoLoginViewController.didFailNotification,
            object: nil
        )
    }

    @objc private func handleAutoLoginDidFail() {
        switchTo(LocalLoginViewController())
    }

    @objc private func handleLanguageDidChange() {
        applyLayoutDirection()
        guard let home = currentChild as? HomeTabBarController else {
            if currentChild is LocalLoginViewController {
                switchTo(LocalLoginViewController(), rebuild: true)
            }
            return
        }
        switchTo(
            HomeTabBarController(
                initialSelectedIndex: home.selectedIndex,
                initialMessageUnreadCount: home.displayedMessageUnreadCount
            ),
            rebuild: true
        )
    }

    private func bindPrimaryColorChange() {
        ThemeState.shared.$currentTheme
            .map(\.primaryColor)
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.rebuildCurrentChild()
            }
            .store(in: &cancellables)
    }

    private func rebuildCurrentChild() {
        if let home = currentChild as? HomeTabBarController {
            switchTo(
                HomeTabBarController(
                    initialSelectedIndex: home.selectedIndex,
                    initialMessageUnreadCount: home.displayedMessageUnreadCount
                ),
                rebuild: true
            )
        } else if currentChild is LocalLoginViewController {
            switchTo(LocalLoginViewController(), rebuild: true)
        }
    }

    private func applyLayoutDirection() {
        DemoLanguageManager.shared.applyLayoutDirection(to: view.window)
        view.semanticContentAttribute = DemoLanguageManager.shared.semanticContentAttribute
    }

    private func switchRoot(for status: LoginStatus) {
        switch status {
        case .logined:
            if !(currentChild is HomeTabBarController) {
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, !(self.currentChild is HomeTabBarController) else { return }
                    self.switchTo(HomeTabBarController())
                }
            }
        case .unlogin:
            if currentChild is AutoLoginViewController {
                return
            }
            if AutoLoginViewController.hasSavedCredentials {
                switchTo(AutoLoginViewController())
            } else if !(currentChild is LocalLoginViewController) {
                switchTo(LocalLoginViewController())
            }
        }
    }

    private func switchTo(_ viewController: UIViewController, rebuild: Bool = false) {
        if !rebuild, type(of: viewController) == type(of: currentChild ?? UIViewController()) {
            return
        }
        let previous = currentChild
        previous?.willMove(toParent: nil)
        addChild(viewController)
        if isVisible {
            previous?.beginAppearanceTransition(false, animated: false)
            viewController.beginAppearanceTransition(true, animated: false)
        }
        viewController.view.frame = view.bounds
        viewController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(viewController.view)
        currentChild = viewController
        previous?.view.removeFromSuperview()
        if isVisible {
            previous?.endAppearanceTransition()
            viewController.endAppearanceTransition()
        }
        previous?.removeFromParent()
        viewController.didMove(toParent: self)
        if let home = viewController as? HomeTabBarController {
            DispatchQueue.main.async { [weak self, weak home] in
                guard let self, let home, self.currentChild === home, home.viewIfLoaded?.window != nil else { return }
                home.preparePushNavigation()
            }
        }
    }
}
