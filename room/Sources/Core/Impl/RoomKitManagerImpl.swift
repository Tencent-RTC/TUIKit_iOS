import UIKit
import Combine
import AtomicXCore

final class RoomKitManagerImpl: RoomKitManager {

    private(set) static var instance: RoomKitManagerImpl?

    override class func getInstance(credentials: RoomKitCredentials) -> RoomKitManagerImpl {
        if let instance = instance { return instance }
        let manager = RoomKitManagerImpl(credentials: credentials)
        instance = manager
        return manager
    }

    override class func destroyInstance() {
        instance?.release()
        instance = nil
    }

    private let credentials: RoomKitCredentials
    private let roomEventSubject = PassthroughSubject<RoomKitEvent, Never>()
    private var interceptors: [RoomKitInterceptorAction: RoomKitInterceptorRegistration] = [:]
    private var uiConfig: RoomKitUIConfig?
    private(set) var contactList: [RoomKitContact]?
    private weak var meetingView: MeetingView?
    private var currentRoomID: String?
    private var isSelfInfoUpdated = false
    private var loginEventCancellable: AnyCancellable?

    private init(credentials: RoomKitCredentials) {
        self.credentials = credentials
        super.init()
        loginEventCancellable = LoginStore.shared.loginEventPublisher
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.handleLoginEvent($0) }
    }

    override var roomEventPublisher: PassthroughSubject<RoomKitEvent, Never> {
        roomEventSubject
    }

    override func createAndJoin(roomID: String, options: RoomKitCreateOptions) async throws {
        try await login()
        meetingView?.closeMeetingPage()
        var createOptions = CreateRoomOptions()
        createOptions.roomName = options.roomName ?? roomID
        createOptions.password = options.password ?? ""
        createOptions.isAllMicrophoneDisabled = options.isAllMicrophoneDisabled
        createOptions.isAllCameraDisabled = options.isAllCameraDisabled
        createOptions.isAllScreenShareDisabled = options.isAllScreenShareDisabled
        createOptions.isAllMessageDisabled = options.isAllMessageDisabled
        let viewController = MeetingViewController(
            roomID: roomID,
            behavior: .createAndJoinRoom(options: createOptions),
            config: RoomConnectConfig(autoEnableMicrophone: options.autoOpenMicrophone,
                                      autoEnableCamera: options.autoOpenCamera,
                                      autoEnableSpeaker: false))
        show(viewController)
    }

    override func join(roomID: String, options: RoomKitJoinOptions) async throws {
        try await login()
        meetingView?.closeMeetingPage()
        let viewController = MeetingViewController(
            roomID: roomID,
            behavior: .join,
            config: RoomConnectConfig(autoEnableMicrophone: options.autoOpenMicrophone,
                                      autoEnableCamera: options.autoOpenCamera,
                                      autoEnableSpeaker: false,
                                      password: options.password))
        show(viewController)
    }

    override func schedule(roomID: String, options: RoomKitScheduleOptions) async throws {
        try await login()
        let viewController = RoomScheduleViewController(roomID: roomID, defaultRoomName: options.defaultRoomName)
        show(viewController)
    }

    override func leave() async throws {
        await exitRoom(reason: .roomLeave) { RoomStore.shared.leaveRoom(completion: $0) }
    }

    override func end() async throws {
        await exitRoom(reason: .roomDismiss) { RoomStore.shared.endRoom(completion: $0) }
    }

    override func setUIConfig(_ options: RoomKitUIConfig) {
        uiConfig = options
        if let theme = options.theme {
            switch theme {
            case .auto: RoomKitThemeController.setMode(.system)
            case .light: RoomKitThemeController.setMode(.light)
            case .dark: RoomKitThemeController.setMode(.dark)
            }
        }
        if let language = options.language {
            switch language {
            case .zhCN: RoomKitResources.setLanguage(.simplifiedChinese)
            case .enUS: RoomKitResources.setLanguage(.english)
            }
        }
    }

    override func setContactList(_ contactList: [RoomKitContact]) {
        self.contactList = contactList
    }

    @discardableResult
    override func onWill(_ action: RoomKitInterceptorAction, handler: @escaping RoomKitInterceptorHandler) -> () -> Void {
        let registered = RoomKitInterceptorRegistration(handler: handler)
        interceptors[action] = registered
        return { [weak self] in
            if self?.interceptors[action] === registered {
                self?.interceptors.removeValue(forKey: action)
            }
        }
    }

    func isIntercepted(_ action: RoomKitInterceptorAction) async -> Bool {
        guard let handler = interceptors[action]?.handler else { return false }
        return await handler() == false
    }

    func attachMeeting(_ view: MeetingView, roomID: String) {
        meetingView = view
        currentRoomID = roomID
    }

    func detachMeeting(_ view: MeetingView) {
        guard meetingView === view else { return }
        meetingView = nil
        currentRoomID = nil
    }

    func onMeetingExited(roomID: String, reason: RoomKitExitReason) {
        roomEventSubject.send(.onRoomExited(RoomKitExitedPayload(roomID: roomID, reason: reason)))
    }

    func shareLinkFor(roomID: String) -> String? {
        switch uiConfig?.shareLink {
        case .url(let value): return value
        case .builder(let build): return build(roomID)
        case nil: return nil
        }
    }

    private func login() async throws {
        let loginState = LoginStore.shared.state.value
        let isLoggedIn = loginState.loginStatus == .logined && loginState.loginUserInfo?.userID == credentials.userID
        if !isLoggedIn {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                LoginStore.shared.login(sdkAppID: Int32(credentials.sdkAppID),
                                        userID: credentials.userID,
                                        userSig: credentials.userSig) { result in
                    switch result {
                    case .success: continuation.resume()
                    case .failure(let error): continuation.resume(throwing: error)
                    }
                }
            }
        }
        await updateSelfInfo()
    }

    private func updateSelfInfo() async {
        if isSelfInfoUpdated { return }
        if credentials.userName == nil && credentials.avatarUrl == nil { return }
        let selfInfo = LoginStore.shared.state.value.loginUserInfo
        if selfInfo?.nickname == credentials.userName && selfInfo?.avatarURL == credentials.avatarUrl {
            isSelfInfoUpdated = true
            return
        }
        let isUpdated: Bool = await withCheckedContinuation { continuation in
            let profile = UserProfile(userID: credentials.userID, nickname: credentials.userName, avatarURL: credentials.avatarUrl)
            LoginStore.shared.setSelfInfo(userProfile: profile) { result in
                continuation.resume(returning: (try? result.get()) != nil)
            }
        }
        isSelfInfoUpdated = isUpdated
    }

    private func exitRoom(reason: RoomKitExitReason, exit: (@escaping CompletionClosure) -> Void) async {
        guard let roomID = currentRoomID else { return }
        AITranscriberStore.create(roomID: roomID).stopTranscription(completion: nil)
        let isExited: Bool = await withCheckedContinuation { continuation in
            exit { result in
                continuation.resume(returning: (try? result.get()) != nil)
            }
        }
        meetingView?.closeMeetingPage()
        if isExited {
            onMeetingExited(roomID: roomID, reason: reason)
        }
    }

    private func handleLoginEvent(_ event: LoginEvent) {
        guard let roomID = currentRoomID else { return }
        switch event {
        case .kickedOffline: onLoginExit(roomID: roomID, reason: .kickedOffline)
        case .loginExpired: onLoginExit(roomID: roomID, reason: .userSigExpired)
        default: break
        }
    }

    private func onLoginExit(roomID: String, reason: RoomKitExitReason) {
        meetingView?.closeMeetingPage()
        onMeetingExited(roomID: roomID, reason: reason)
    }

    private func show(_ viewController: UIViewController) {
        guard let hostViewController = keyWindowRootViewController() else { return }
        if let navigationController = hostViewController.navigationController {
            navigationController.pushViewController(viewController, animated: true)
        } else {
            let navigationController = UINavigationController(rootViewController: viewController)
            navigationController.navigationBar.isHidden = true
            navigationController.modalPresentationStyle = .fullScreen
            hostViewController.present(navigationController, animated: true)
        }
    }

    private func keyWindowRootViewController() -> UIViewController? {
        let keyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        var topViewController = keyWindow?.rootViewController
        while let presented = topViewController?.presentedViewController, !(presented is UIAlertController) {
            topViewController = presented
        }
        return topViewController
    }

    private func release() {
        loginEventCancellable = nil
        RoomStore.shared.leaveRoom(completion: nil)
        LoginStore.shared.logout(completion: nil)
        meetingView?.closeMeetingPage()
        meetingView = nil
        currentRoomID = nil
        interceptors.removeAll()
        uiConfig = nil
        contactList = nil
    }
}

private final class RoomKitInterceptorRegistration {
    let handler: RoomKitInterceptorHandler

    init(handler: @escaping RoomKitInterceptorHandler) {
        self.handler = handler
    }
}
