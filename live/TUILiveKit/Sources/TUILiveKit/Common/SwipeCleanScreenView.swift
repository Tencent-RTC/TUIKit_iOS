import UIKit

@MainActor class SwipeCleanScreenView: UIView, UIGestureRecognizerDelegate {
    var swipeEnabled: Bool { true }
    var consumesDownEvent: Bool { false }

    func onSwipeRight() {}
    func onSwipeLeft() {}

    private let horizontalPan = UIPanGestureRecognizer()
    private var swipeConsumed = false
    private var swipeThreshold: CGFloat { min(54, bounds.width * 0.14) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        horizontalPan.addTarget(self, action: #selector(handleHorizontalPan(_:)))
        horizontalPan.delegate = self
        horizontalPan.cancelsTouchesInView = false
        addGestureRecognizer(horizontalPan)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refreshSwipeTouchConsumption() { horizontalPan.cancelsTouchesInView = consumesDownEvent }

    @objc private func handleHorizontalPan(_ recognizer: UIPanGestureRecognizer) {
        guard swipeEnabled else { return }
        switch recognizer.state {
        case .began: swipeConsumed = false
        case .changed:
            guard !swipeConsumed else { return }
            let translationX = recognizer.translation(in: self).x
            if translationX >= swipeThreshold {
                swipeConsumed = true
                onSwipeRight()
            } else if translationX <= -swipeThreshold {
                swipeConsumed = true
                onSwipeLeft()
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
