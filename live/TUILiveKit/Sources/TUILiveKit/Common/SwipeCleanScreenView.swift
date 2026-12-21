import UIKit

@MainActor class SwipeCleanScreenView: UIView, UIGestureRecognizerDelegate {
    var swipeEnabled: Bool { true }
    var consumesDownEvent: Bool { isCleanMode }

    private(set) var isCleanMode = false

    func onSwipeRight() {}
    func onSwipeLeft() {}

    private func handleSwipeRight() {
        guard !isCleanMode else { return }
        setCleanMode(true, animated: true)
    }

    private func handleSwipeLeft() {
        guard isCleanMode else { return }
        setCleanMode(false, animated: true)
    }

    private let horizontalPan = UIPanGestureRecognizer()
    private var swipeConsumed = false
    private var swipeThreshold: CGFloat { min(54, bounds.width * 0.14) }
    private var movableContentView: UIView?
    private var audienceProgressHandler: ((CGFloat, CGFloat) -> Void)?
    private var cleanRestoreView: UIView?
    private var cleanModeAnimationCompletion: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        horizontalPan.addTarget(self, action: #selector(handleHorizontalPan(_:)))
        horizontalPan.delegate = self
        horizontalPan.cancelsTouchesInView = false
        addGestureRecognizer(horizontalPan)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refreshSwipeTouchConsumption() { horizontalPan.cancelsTouchesInView = consumesDownEvent }

    func setCleanAnimationViews(
        movableView: UIView, audienceProgress: ((CGFloat, CGFloat) -> Void)?, restoreView: UIView,
        animationCompletion: (() -> Void)?
    ) {
        movableContentView = movableView
        audienceProgressHandler = audienceProgress
        cleanRestoreView = restoreView
        cleanModeAnimationCompletion = animationCompletion
    }

    func setCleanMode(_ clean: Bool, animated: Bool) {
        guard isCleanMode != clean else { return }
        isCleanMode = clean
        if clean { onSwipeRight() } else { onSwipeLeft() }
        refreshSwipeTouchConsumption()
        let targetProgress: CGFloat = clean ? 1 : 0
        cleanRestoreView?.isHidden = false
        let changes: () -> Void = { [weak self] in self?.applyCleanScreenProgress(targetProgress) }
        let completion: (Bool) -> Void = { [weak self] _ in self?.cleanModeAnimationCompletion?() }
        if animated {
            UIView.animate(
                withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .curveEaseOut, .allowUserInteraction],
                animations: changes, completion: completion)
        } else {
            changes()
            completion(true)
        }
    }

    private func applyCleanScreenProgress(_ progress: CGFloat) {
        let clampedProgress = min(max(progress, 0), 1)
        let travelDistance = max(bounds.width, 1)
        movableContentView?.transform = CGAffineTransform(translationX: travelDistance * clampedProgress, y: 0)
        movableContentView?.alpha = 1 - clampedProgress
        audienceProgressHandler?(clampedProgress, travelDistance)
        cleanRestoreView?.alpha = clampedProgress
    }

    @objc private func handleHorizontalPan(_ recognizer: UIPanGestureRecognizer) {
        guard swipeEnabled else { return }
        switch recognizer.state {
        case .began: swipeConsumed = false
        case .changed:
            guard !swipeConsumed else { return }
            let translationX = recognizer.translation(in: self).x
            if translationX >= swipeThreshold {
                swipeConsumed = true
                handleSwipeRight()
            } else if translationX <= -swipeThreshold {
                swipeConsumed = true
                handleSwipeLeft()
            }
        case .ended, .cancelled, .failed: swipeConsumed = false
        default: break
        }
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        guard swipeEnabled else { return false }
        let velocity = pan.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y) * 1.15
    }
}
