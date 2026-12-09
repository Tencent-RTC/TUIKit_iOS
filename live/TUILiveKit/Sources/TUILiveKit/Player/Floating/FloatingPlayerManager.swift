import AtomicXCore
import Combine
import UIKit

public final class PlayerPageRoute {
    public let pageID = UUID().uuidString
    public let liveID: String
    public let autoEnterRoom: Bool
    public let restoreID: String

    public init(liveID: String = "", autoEnterRoom: Bool = false, restoreID: String = "") {
        self.liveID = liveID
        self.autoEnterRoom = autoEnterRoom
        self.restoreID = restoreID
    }
}

@MainActor public final class FloatingPlayerManager {
    private static weak var navigationController: UINavigationController?
    private static var makePlayerViewController: ((PlayerPageRoute) -> UIViewController)?
    private static var isAvailable: (() -> Bool)?
    private static var session: FloatingSession?
    private static var dismissListeners: [FloatingDismissListener] = []
    private static var applicationObservers: [NSObjectProtocol] = []
    private static var revision: Int = 0

    public static func bindNavigation(
        _ navigationController: UINavigationController,
        makePlayerViewController: @escaping (PlayerPageRoute) -> UIViewController,
        isAvailable: @escaping () -> Bool = { true }
    ) -> () -> Void {
        FloatingPlayerManager.navigationController = navigationController
        FloatingPlayerManager.makePlayerViewController = makePlayerViewController
        FloatingPlayerManager.isAvailable = isAvailable
        return {
            FloatingPlayerManager.revision += 1
            FloatingPlayerManager.navigationController = nil
            FloatingPlayerManager.makePlayerViewController = nil
            FloatingPlayerManager.isAvailable = nil
            FloatingPlayerManager.release()
        }
    }

    public static func enterPlayerPage(_ liveID: String, autoEnterRoom: Bool = true) {
        guard let navigationController, let makePlayerViewController, isAvailable?() ?? false, !liveID.isEmpty,
            navigationController.transitionCoordinator == nil
        else { return }
        release()
        let route = PlayerPageRoute(liveID: liveID, autoEnterRoom: autoEnterRoom)
        navigationController.pushViewController(makePlayerViewController(route), animated: true)
    }

    public static func closePlayerPage(_ route: PlayerPageRoute) {
        guard let navigationController, navigationController.topViewController != nil else { return }
        navigationController.popViewController(animated: true)
    }

    public static func isPageCurrent(_ route: PlayerPageRoute) -> Bool {
        guard let navigationController, navigationController.topViewController != nil else { return false }
        return navigationController.transitionCoordinator == nil
    }

    public static func invalidateNavigation() { revision += 1 }

    public static func isFloating(liveID: String = "") -> Bool {
        guard let session, session.isFloating else { return false }
        return liveID.isEmpty || session.liveID == liveID
    }

    public static func addFloatingDismissListener(_ listener: @escaping (String) -> Void) -> () -> Void {
        let entry = FloatingDismissListener(listener)
        dismissListeners.append(entry)
        return { dismissListeners.removeAll { $0 === entry } }
    }

    public static func enterFloatingView(
        player: AtomicPlayer, liveID: String, hostUserID: String, isPlaying: Bool, isJoinedChannel: Bool,
        onHandedOver: () -> Void
    ) -> Bool {
        let userID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        guard session == nil, let navigationController, navigationController.viewControllers.count > 1,
            navigationController.transitionCoordinator == nil, isAvailable?() ?? false, !userID.isEmpty,
            !liveID.isEmpty, let floatingWindow = makeFloatingWindow()
        else { return false }
        revision += 1
        let floatingView = FloatingPlayerView(liveID: liveID)
        let newSession = FloatingSession(
            player: player, liveID: liveID, hostUserID: hostUserID, userID: userID, isPlaying: isPlaying,
            isJoinedChannel: isJoinedChannel, floatingWindow: floatingWindow, floatingView: floatingView)
        session = newSession

        floatingView.onClose = { release() }
        floatingView.onTap = { restorePlayerPage() }
        floatingView.onDrag = { translation in moveFloatingWindow(floatingWindow, by: translation) }
        floatingWindow.rootViewController = makeRootViewController(floatingView)
        floatingWindow.isHidden = false

        (navigationController.topViewController as? PlayerViewController)?.prepareForFloating(liveID: liveID)
        player.setView(floatingView.coreView)
        onHandedOver()
        newSession.isFloating = true
        setupSessionObservers(newSession)
        setupApplicationObservers()
        navigationController.popViewController(animated: true)
        LiveKitLog.info("[PiP] handed over liveID=\(liveID) player=\(ObjectIdentifier(player))")
        return true
    }

    public static func getAtomicPlayer(liveID: String, onRestored: (Bool, Bool) -> Void) -> AtomicPlayer? {
        guard let session, session.isRestoring, !session.isFloating, session.liveID == liveID,
            session.userID == LoginStore.shared.state.value.loginUserInfo?.userID
        else { return nil }
        self.session = nil
        session.cancellables.removeAll()
        removeApplicationObservers()
        session.floatingWindow.isHidden = true
        session.floatingWindow.rootViewController = nil
        onRestored(session.isPlaying, session.isJoinedChannel)
        LiveKitLog.info("[PiP] claimed liveID=\(liveID) player=\(ObjectIdentifier(session.player))")
        return session.player
    }

    public static func releaseUnclaimed(restoreID: String) {
        guard let session, session.isRestoring, !restoreID.isEmpty, session.restoreID == restoreID else { return }
        release()
    }

    public static func release() {
        guard let session else { return }
        self.session = nil
        session.cancellables.removeAll()
        session.floatingWindow.isHidden = true
        session.floatingWindow.rootViewController = nil
        if session.isSystemPiP { setPictureInPictureEnabled(session, enabled: false) }
        if session.isPlaying { session.player.stopPlay() }
        if session.isJoinedChannel { session.player.leaveChannel() }
        removeApplicationObservers()
        notifyFloatingDismissed(session.liveID)
    }

    private static func restorePlayerPage() {
        guard let session, session.isFloating, let navigationController, let makePlayerViewController,
            navigationController.transitionCoordinator == nil, isAvailable?() ?? false,
            session.userID == LoginStore.shared.state.value.loginUserInfo?.userID
        else { return }
        session.isRestoring = true
        session.isFloating = false
        session.floatingWindow.isHidden = true
        if session.isSystemPiP {
            setPictureInPictureEnabled(session, enabled: false)
            session.isSystemPiP = false
        }
        let route = PlayerPageRoute(liveID: session.liveID, autoEnterRoom: true, restoreID: session.restoreID)
        let controller = makePlayerViewController(route)
        navigationController.pushViewController(controller, animated: true)
        if let coordinator = navigationController.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { _ in
                Task { @MainActor in releaseUnclaimed(restoreID: route.restoreID) }
            }
        } else {
            controller.view.layoutIfNeeded()
            Task { @MainActor in releaseUnclaimed(restoreID: route.restoreID) }
        }
    }

    private static func setupSessionObservers(_ session: FloatingSession) {
        session.player.playerEvent.receive(on: DispatchQueue.main).sink { [weak session] event in
            guard let session, FloatingPlayerManager.session === session else { return }
            switch event {
            case .liveEnded, .kickedOut: release()
            default: break
            }
        }.store(in: &session.cancellables)
        LoginStore.shared.loginEventPublisher.receive(on: DispatchQueue.main).sink { [weak session] _ in
            guard let session, FloatingPlayerManager.session === session else { return }
            release()
        }.store(in: &session.cancellables)
    }

    private static func makeFloatingWindow() -> FloatingWindow? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first {
            $0.activationState == .foregroundActive
        }
        guard let scene else { return nil }
        let size = CGSize(width: 120, height: 180)
        let screenBounds = scene.screen.bounds
        let safeTop = scene.windows.first?.safeAreaInsets.top ?? 0
        let origin = CGPoint(
            x: max(12, screenBounds.width - size.width - 12),
            y: max(safeTop + 12, (screenBounds.height - size.height) / 2))
        let window = FloatingWindow(windowScene: scene)
        window.frame = CGRect(origin: origin, size: size)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        window.backgroundColor = .clear
        window.layer.cornerRadius = 12
        window.layer.masksToBounds = true
        return window
    }

    private static func makeRootViewController(_ view: FloatingPlayerView) -> UIViewController {
        let controller = UIViewController()
        controller.view = view
        return controller
    }

    private static func moveFloatingWindow(_ window: FloatingWindow, by translation: CGPoint) {
        guard let scene = window.windowScene else { return }
        let bounds = scene.screen.bounds
        var frame = window.frame
        frame.origin.x = min(max(12, frame.origin.x + translation.x), bounds.width - frame.width - 12)
        frame.origin.y = min(
            max((scene.windows.first?.safeAreaInsets.top ?? 0) + 12, frame.origin.y + translation.y),
            bounds.height - frame.height - 12)
        window.frame = frame
    }

    private static func setupApplicationObservers() {
        removeApplicationObservers()
        let center = NotificationCenter.default
        let background = center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in Task { @MainActor in FloatingPlayerManager.handleEnterBackground() } }
        let active = center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) {
            _ in Task { @MainActor in FloatingPlayerManager.handleBecomeActive() }
        }
        applicationObservers = [background, active]
    }

    private static func removeApplicationObservers() {
        applicationObservers.forEach { NotificationCenter.default.removeObserver($0) }
        applicationObservers.removeAll()
    }

    private static func handleEnterBackground() {
        guard let session, session.isFloating, !session.isSystemPiP else { return }
        session.floatingWindow.isHidden = true
        setPictureInPictureEnabled(session, enabled: true)
        session.isSystemPiP = true
    }

    private static func handleBecomeActive() {
        guard let session, session.isSystemPiP else { return }
        setPictureInPictureEnabled(session, enabled: false)
        session.isSystemPiP = false
        session.player.setView(session.floatingView.coreView)
        session.floatingWindow.isHidden = false
    }

    private static func setPictureInPictureEnabled(_ session: FloatingSession, enabled: Bool) {
        let value: [String: Any] = [
            "enable": enabled, "canvas": ["width": 1280, "height": 720, "backgroundColor": "#322542"],
            "regions": [
                ["userId": session.hostUserID, "width": 1.0, "height": 1.0, "x": 0.0, "y": 0.0, "streamType": "high"]
            ],
        ]
        session.player.enableAdvancedFeature(key: "enablePictureInPicture", value: value)
    }

    private static func notifyFloatingDismissed(_ liveID: String) {
        guard !liveID.isEmpty else { return }
        DispatchQueue.main.async { dismissListeners.forEach { $0.listener(liveID) } }
    }
}

private final class FloatingDismissListener {
    let listener: (String) -> Void
    init(_ listener: @escaping (String) -> Void) { self.listener = listener }
}

@MainActor private final class FloatingSession {
    let restoreID = UUID().uuidString
    let player: AtomicPlayer
    let liveID: String
    let hostUserID: String
    let userID: String
    let isPlaying: Bool
    let isJoinedChannel: Bool
    let floatingWindow: FloatingWindow
    let floatingView: FloatingPlayerView
    var isFloating = false
    var isSystemPiP = false
    var isRestoring = false
    var cancellables = Set<AnyCancellable>()

    init(
        player: AtomicPlayer, liveID: String, hostUserID: String, userID: String, isPlaying: Bool,
        isJoinedChannel: Bool, floatingWindow: FloatingWindow, floatingView: FloatingPlayerView
    ) {
        self.player = player
        self.liveID = liveID
        self.hostUserID = hostUserID
        self.userID = userID
        self.isPlaying = isPlaying
        self.isJoinedChannel = isJoinedChannel
        self.floatingWindow = floatingWindow
        self.floatingView = floatingView
    }
}
