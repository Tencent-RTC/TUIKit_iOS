import SnapKit
import UIKit

final class CallWindow {

    private enum FloatingLayout {
        static let edgeInset: CGFloat = 16
        static let startTop: CGFloat = 112
        static let width: CGFloat = 92
        static let height: CGFloat = 164
        static let designWidth: CGFloat = 393
        static let padScale: CGFloat = 1.5
        static let snapDuration: TimeInterval = 0.26
    }

    private var window: UIWindow?
    private var bannerWindow: UIWindow?
    private var bannerView: IncomingBannerView?
    private(set) var isFloating = false
    private var isDragging = false
    private var layoutBounds: CGRect = .zero
    private var panBeganOrigin: CGPoint = .zero
    private var panBeganPoint: CGPoint = .zero
    private var snapAnimator: UIViewPropertyAnimator?
    private var orientationObserver: NSObjectProtocol?

    var isShowing: Bool {
        window?.isHidden == false
    }

    var isBannerShowing: Bool {
        bannerWindow?.isHidden == false
    }

    init() {
        orientationObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.refreshFloatingLayout()
                self?.refreshBannerLayout()
            }
        }
    }

    deinit {
        if let orientationObserver {
            NotificationCenter.default.removeObserver(orientationObserver)
        }
    }

    func showFullScreen(_ controller: UIViewController) {
        if window == nil {
            window = makeWindow(background: CallKitTheme.audioBackgroundBottom)
        }
        stopSnapAnimation()
        isFloating = false
        guard let window else { return }
        window.backgroundColor = CallKitTheme.audioBackgroundBottom
        window.frame = sceneBounds(of: window)
        window.rootViewController = controller
        window.isHidden = false
    }

    func handOverCameraPreview() -> Bool {
        (window?.rootViewController as? CallViewController)?.handOverCameraPreview() ?? false
    }

    func showFloating(onTap: @escaping () -> Void) {
        guard let window else { return }
        let controller = FloatWindowViewController()
        controller.onTap = onTap
        controller.onPan = { [weak self] gesture in self?.handlePan(gesture) }
        controller.onSizeTransition = { [weak self] in self?.refreshFloatingLayout() }
        stopSnapAnimation()
        isFloating = true
        isDragging = false
        window.rootViewController = controller
        window.backgroundColor = .clear
        let bounds = sceneBounds(of: window)
        let size = floatingSize()
        let maxX = max(0, bounds.width - size.width)
        let maxY = max(0, bounds.height - size.height)
        let x = min(max(0, bounds.width - size.width - FloatingLayout.edgeInset), maxX)
        let y = min(FloatingLayout.startTop, maxY)
        window.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
        layoutBounds = bounds
        window.isHidden = false
    }

    func refreshFloatingLayout() {
        guard isFloating, !isDragging, let window, !window.isHidden else { return }
        let bounds = sceneBounds(of: window)
        let previous = layoutBounds.isEmpty ? bounds : layoutBounds
        let current = window.frame
        let onRight = current.midX > previous.width / 2
        let edgeInset = max(0, onRight ? previous.width - current.maxX : current.minX)
        let yRatio = current.origin.y / max(1, previous.height - current.height)
        let size = floatingSize()
        let maxX = max(0, bounds.width - size.width)
        let maxY = max(0, bounds.height - size.height)
        let x = min(max(0, onRight ? bounds.width - size.width - edgeInset : edgeInset), maxX)
        let y = max(0, min(yRatio * max(1, maxY), maxY))
        window.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
        layoutBounds = bounds
    }

    private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard isFloating, let window else { return }
        let bounds = sceneBounds(of: window)
        let space = window.windowScene?.coordinateSpace ?? window.screen.coordinateSpace
        let point = window.convert(gesture.location(in: window), to: space)
        switch gesture.state {
        case .began:
            stopSnapAnimation()
            isDragging = true
            panBeganOrigin = window.frame.origin
            panBeganPoint = point
        case .changed:
            let size = window.frame.size
            let x = panBeganOrigin.x + point.x - panBeganPoint.x
            let y = panBeganOrigin.y + point.y - panBeganPoint.y
            window.frame = CGRect(x: max(0, min(x, bounds.width - size.width)),
                                  y: max(0, min(y, bounds.height - size.height)),
                                  width: size.width,
                                  height: size.height)
        case .ended, .cancelled, .failed:
            isDragging = false
            layoutBounds = bounds
            let maxX = max(0, bounds.width - window.frame.width)
            let preferredX = window.frame.midX < bounds.width / 2
                ? FloatingLayout.edgeInset
                : bounds.width - window.frame.width - FloatingLayout.edgeInset
            let targetX = min(max(0, preferredX), maxX)
            let animator = UIViewPropertyAnimator(duration: FloatingLayout.snapDuration,
                                                  controlPoint1: CGPoint(x: 0.22, y: 1),
                                                  controlPoint2: CGPoint(x: 0.36, y: 1)) {
                window.frame.origin.x = targetX
            }
            snapAnimator = animator
            animator.startAnimation()
        default:
            break
        }
    }

    private func stopSnapAnimation() {
        snapAnimator?.stopAnimation(true)
        snapAnimator = nil
    }

    private func floatingSize() -> CGSize {
        CGSize(width: Self.scaled(FloatingLayout.width), height: Self.scaled(FloatingLayout.height))
    }

    private func refreshBannerLayout() {
        guard let bannerWindow, !bannerWindow.isHidden else { return }
        bannerWindow.frame = bannerFrame(for: bannerWindow)
    }

    private func bannerFrame(for window: UIWindow) -> CGRect {
        let bounds = sceneBounds(of: window)
        var topInset: CGFloat = 0
        if let scene = window.windowScene ?? activeWindowScene() {
            let hostWindow = scene.windows.first { !$0.isHidden && $0.windowLevel == .normal }
            topInset = hostWindow?.safeAreaInsets.top ?? 0
            if topInset == 0 {
                topInset = scene.statusBarManager?.statusBarFrame.height ?? 0
            }
        }
        return CGRect(x: 0, y: 0, width: bounds.width, height: topInset + 8 + 72 + 8)
    }

    private func sceneBounds(of window: UIWindow) -> CGRect {
        window.windowScene?.coordinateSpace.bounds ?? UIScreen.main.bounds
    }

    private static func scaled(_ value: CGFloat) -> CGFloat {
        if UIDevice.current.userInterfaceIdiom == .pad { return value * FloatingLayout.padScale }
        let bounds = UIScreen.main.bounds
        return value * min(bounds.width, bounds.height) / FloatingLayout.designWidth
    }

    func showBanner(_ banner: IncomingBannerView) {
        if bannerWindow == nil {
            let window = makeWindow(background: .clear)
            window.rootViewController = BannerHostViewController()
            bannerWindow = window
        }
        guard let host = bannerWindow?.rootViewController?.view as? BannerPassthroughView else { return }
        bannerView?.removeFromSuperview()
        bannerView = banner
        host.touchable = banner
        host.addSubview(banner)
        banner.snp.makeConstraints { make in
            make.top.equalTo(host.safeAreaLayoutGuide.snp.top).offset(8)
            make.leading.trailing.equalToSuperview().inset(12)
            make.height.equalTo(72)
        }
        if let bannerWindow {
            bannerWindow.frame = bannerFrame(for: bannerWindow)
        }
        bannerWindow?.isHidden = false

        banner.transform = CGAffineTransform(translationX: 0, y: -120)
        UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseOut) {
            banner.transform = .identity
        }
    }

    func dismissBanner() {
        guard let bannerWindow, bannerWindow.isHidden == false else { return }
        bannerWindow.isUserInteractionEnabled = false
        let banner = bannerView
        UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseIn) {
            banner?.transform = CGAffineTransform(translationX: 0, y: -120)
        } completion: { _ in
            bannerWindow.isHidden = true
            bannerWindow.rootViewController = nil
            banner?.removeFromSuperview()
        }
        self.bannerWindow = nil
        bannerView = nil
    }

    func dismiss() {
        stopSnapAnimation()
        isFloating = false
        isDragging = false
        layoutBounds = .zero
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    private func makeWindow(background: UIColor?) -> UIWindow {
        let window = activeWindowScene().map(UIWindow.init(windowScene:)) ?? UIWindow(frame: UIScreen.main.bounds)
        window.windowLevel = .alert + 1
        window.backgroundColor = background
        return window
    }

    private func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
    }
}

private final class BannerPassthroughView: UIView {

    weak var touchable: UIView?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let touchable else { return false }
        return touchable.point(inside: convert(point, to: touchable), with: event)
    }
}

private final class BannerHostViewController: UIViewController {

    override func loadView() {
        view = BannerPassthroughView()
    }
}
