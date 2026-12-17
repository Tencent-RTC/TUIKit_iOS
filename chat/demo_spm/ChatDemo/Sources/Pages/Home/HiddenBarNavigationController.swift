import TUIChatKit
import UIKit

internal final class HiddenBarNavigationController: UINavigationController, UIGestureRecognizerDelegate, UINavigationControllerDelegate {
    /// 即将显示的页面是否是栈底根页。主页容器据此显隐自定义底部 tab 栏：
    /// 与 Android 一致，只要进入二级页面（栈深度 > 1）就盖住 tab 栏，不依赖各页面是否设置 `hidesBottomBarWhenPushed`。
    internal var onWillShowPage: ((_ isRoot: Bool, _ animated: Bool) -> Void)?
    internal var onDidShowPage: ((_ isRoot: Bool) -> Void)?

    internal override func viewDidLoad() {
        super.viewDidLoad()
        setNavigationBarHidden(true, animated: false)
        interactivePopGestureRecognizer?.delegate = self
        delegate = self
    }

    internal func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }

    /// 转场结束后再按最终栈深度校正一次 tab 栏：willShow 阶段的显隐可能被转场（尤其是侧滑返回被取消/中断）打断，
    /// 这里保证 tab 栏状态始终与「当前停留的页面是不是根页」一致，不会停留在消失或半透明状态。
    internal func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        onDidShowPage?(viewController === navigationController.viewControllers.first)
    }

    internal func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        setNavigationBarHidden(!(viewController is SystemNavigationBarPage), animated: animated)
        onWillShowPage?(viewController === navigationController.viewControllers.first, animated)
        // 侧滑返回被取消时页面仍停留在二级页，需要把 tab 栏状态还原。
        navigationController.transitionCoordinator?.notifyWhenInteractionChanges { [weak self, weak navigationController] context in
            guard context.isCancelled, let self, let navigationController else { return }
            self.onWillShowPage?(navigationController.topViewController === navigationController.viewControllers.first, false)
        }
    }
}
