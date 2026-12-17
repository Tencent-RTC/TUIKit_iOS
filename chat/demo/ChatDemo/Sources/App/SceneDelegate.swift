import TUIChatKit
import UIKit
import UserNotifications

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        DemoLanguageManager.shared.applyLayoutDirection(to: window)
        ThemeState.shared.applyTheme(to: window)
        window.rootViewController = RootViewController()
        window.makeKeyAndVisible()
        self.window = window
        DemoLoginManager.shared.ensureCallEngineInitializedIfNeeded()
    }
}
