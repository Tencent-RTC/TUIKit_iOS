import UIKit

public protocol RouterContext: AnyObject {
    var presenter: UIViewController? { get }
    var navigationController: UINavigationController? { get }
    func push(_ viewController: UIViewController, animated: Bool)
    @discardableResult func pop(animated: Bool) -> UIViewController?
    @discardableResult func popToRoot(animated: Bool) -> [UIViewController]?
    func present(_ viewController: UIViewController, animated: Bool, completion: (() -> Void)?)
    func dismiss(animated: Bool, completion: (() -> Void)?)
}

public extension RouterContext where Self: UIViewController {
    var presenter: UIViewController? { self }

    func push(_ viewController: UIViewController, animated: Bool) {
        navigationController?.pushViewController(viewController, animated: animated)
    }

    @discardableResult
    func pop(animated: Bool) -> UIViewController? {
        guard let navigationController else { return nil }
        if navigationController.viewControllers.count > 1 {
            return navigationController.popViewController(animated: animated)
        }
        if navigationController.presentingViewController != nil {
            navigationController.dismiss(animated: animated)
        }
        return nil
    }

    @discardableResult
    func popToRoot(animated: Bool) -> [UIViewController]? {
        navigationController?.popToRootViewController(animated: animated)
    }
}

func closePage(_ routerContext: RouterContext?, animated: Bool) {
    guard let routerContext, let viewController = routerContext as? UIViewController,
          let navigationController = viewController.navigationController else { return }
    navigationController.presentedViewController?.dismiss(animated: false)
    if navigationController.viewControllers.last !== viewController {
        navigationController.popToViewController(viewController, animated: false)
    }
    routerContext.pop(animated: animated)
}
