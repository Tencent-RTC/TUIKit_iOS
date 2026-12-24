import UIKit
import SnapKit

internal final class ChatMeetingContainer: UIViewController, UIGestureRecognizerDelegate {
    var canMinimize: (() -> Bool)?
    var onMinimize: (() -> Void)?
    var onMeetingViewUnavailable: (() -> Void)?
    private let roomID: String
    private let meetingTitle: String
    private let behavior: ChatRoomBehavior
    private var previousIdleTimer = false
    private weak var gestureHost: UIViewController?

    func makeMeetingController() -> UIViewController? {
        ChatRoomEventPublisher.makeMeetingController(roomID: roomID, title: meetingTitle, behavior: behavior)
    }

    init(roomID: String, title: String = "", behavior: ChatRoomBehavior) {
        self.roomID = roomID
        self.meetingTitle = title
        self.behavior = behavior
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        guard let meeting = ChatRoomEventPublisher.requestMeetingView(
            roomID: roomID, title: meetingTitle, behavior: behavior, host: self
        ) else {
            DispatchQueue.main.async { [weak self] in self?.onMeetingViewUnavailable?() }
            return
        }
        view.addSubview(meeting)
        meeting.snp.makeConstraints { $0.edges.equalToSuperview() }
        installMinimizeGesture(on: self)
    }

    func installMinimizeGesture(on host: UIViewController) {
        gestureHost = host
        let edgePan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgePan(_:)))
        edgePan.edges = .left
        edgePan.delegate = self
        host.view.addGestureRecognizer(edgePan)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let host = gestureHost, let navigation = host.navigationController else { return false }
        return navigation.topViewController === host && navigation.transitionCoordinator == nil
            && host.presentedViewController == nil && host.viewIfLoaded?.window != nil && canMinimize?() == true
    }

    static func shouldMinimize(translation: CGPoint, velocity: CGPoint, width: CGFloat) -> Bool {
        guard width > 0, translation.x > 0, translation.x > abs(translation.y) else {
            return false
        }
        return translation.x >= min(80, width * 0.2)
            || (translation.x >= 20 && velocity.x >= 500 && velocity.x > abs(velocity.y))
    }

    @objc private func handleEdgePan(_ gesture: UIScreenEdgePanGestureRecognizer) {
        guard gesture.state == .ended, gestureRecognizerShouldBegin(gesture), let hostView = gesture.view,
              Self.shouldMinimize(
                  translation: gesture.translation(in: hostView),
                  velocity: gesture.velocity(in: hostView),
                  width: hostView.bounds.width
              ) else {
            return
        }
        onMinimize?()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        previousIdleTimer = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = previousIdleTimer
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var shouldAutorotate: Bool { false }
}

internal final class ChatMeetingNavigationController: UINavigationController, UIViewControllerTransitioningDelegate {
    var onMeetingClosed: (() -> Void)?
    private let landing = UIViewController()
    private let meeting: ChatMeetingContainer
    private var roomController: UIViewController?
    private var closeRequested = false
    private var dismissalRequested = false

    var isClosing: Bool { dismissalRequested || isBeingDismissed }

    func prepareMeetingPage() {
        guard roomController == nil, let controller = meeting.makeMeetingController() else { return }
        roomController = controller
        restoreMeeting()
        meeting.installMinimizeGesture(on: controller)
    }

    func restoreMeeting() {
        setViewControllers([landing, roomController ?? meeting], animated: false)
    }

    init(meeting: ChatMeetingContainer) {
        self.meeting = meeting
        super.init(nibName: nil, bundle: nil)
        setViewControllers([landing, meeting], animated: false)
        setNavigationBarHidden(true, animated: false)
        interactivePopGestureRecognizer?.isEnabled = false
        modalPresentationStyle = .custom
        transitioningDelegate = self
        overrideUserInterfaceStyle = .unspecified
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
    }

    override func popToRootViewController(animated: Bool) -> [UIViewController]? {
        if viewControllers.count > 1, requestMeetingClose() { return nil }
        return super.popToRootViewController(animated: animated)
    }

    override func popViewController(animated: Bool) -> UIViewController? {
        if viewControllers.count == 2, requestMeetingClose() { return nil }
        return super.popViewController(animated: animated)
    }

    private func requestMeetingClose() -> Bool {
        guard !closeRequested, !isClosing else { return true }
        guard onMeetingClosed != nil else { return false }
        closeRequested = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.closeRequested = false
            self.onMeetingClosed?()
        }
        return true
    }

    func dismissMeeting(animated: Bool, completion: (() -> Void)? = nil) {
        guard let presenter = presentingViewController else {
            completion?()
            return
        }
        guard !isClosing else { return }
        dismissalRequested = true
        let dismissFromPresenter = { [self] in
            guard presenter.presentedViewController === self else {
                dismissalRequested = false
                completion?()
                return
            }
            presenter.dismiss(animated: animated && !UIAccessibility.isReduceMotionEnabled) { [self] in
                dismissalRequested = false
                completion?()
            }
        }
        if isBeingPresented, let transition = transitionCoordinator,
           transition.animate(alongsideTransition: nil, completion: { _ in dismissFromPresenter() }) {
            return
        }
        dismissFromPresenter()
    }

    func presentationController(forPresented presented: UIViewController, presenting: UIViewController?,
                                source: UIViewController) -> UIPresentationController? {
        ChatMeetingPresentationController(presentedViewController: presented, presenting: presenting)
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        ChatMeetingDismissalAnimator()
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var shouldAutorotate: Bool { false }
}

private final class ChatMeetingPresentationController: UIPresentationController {
    override var shouldRemovePresentersView: Bool { false }
    override var adaptivePresentationStyle: UIModalPresentationStyle { .none }
}

private final class ChatMeetingDismissalAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval { 0.26 }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        guard let meetingView = transitionContext.view(forKey: .from) else {
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            return
        }
        let container = transitionContext.containerView
        let originalTransform = meetingView.transform
        let distance = container.bounds.maxX - meetingView.frame.minX
        UIView.animate(withDuration: transitionDuration(using: transitionContext), delay: 0, options: .curveEaseOut) {
            meetingView.transform = originalTransform.translatedBy(x: distance, y: 0)
        } completion: { _ in
            let completed = !transitionContext.transitionWasCancelled
            if completed { meetingView.removeFromSuperview() }
            meetingView.transform = originalTransform
            transitionContext.completeTransition(completed)
        }
    }
}
