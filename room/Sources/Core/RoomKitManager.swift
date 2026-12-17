import UIKit
import Combine

public struct RoomKitCredentials {
    public let sdkAppID: Int
    public let userID: String
    public let userSig: String
    public let userName: String?
    public let avatarUrl: String?

    public init(sdkAppID: Int, userID: String, userSig: String, userName: String? = nil, avatarUrl: String? = nil) {
        self.sdkAppID = sdkAppID
        self.userID = userID
        self.userSig = userSig
        self.userName = userName
        self.avatarUrl = avatarUrl
    }
}

public struct RoomKitCreateOptions {
    public let password: String?
    public let roomName: String?
    public let autoOpenMicrophone: Bool
    public let autoOpenCamera: Bool
    public let isAllMicrophoneDisabled: Bool
    public let isAllCameraDisabled: Bool
    public let isAllScreenShareDisabled: Bool
    public let isAllMessageDisabled: Bool

    public init(
        password: String? = nil,
        roomName: String? = nil,
        autoOpenMicrophone: Bool = false,
        autoOpenCamera: Bool = false,
        isAllMicrophoneDisabled: Bool = false,
        isAllCameraDisabled: Bool = false,
        isAllScreenShareDisabled: Bool = false,
        isAllMessageDisabled: Bool = false
    ) {
        self.password = password
        self.roomName = roomName
        self.autoOpenMicrophone = autoOpenMicrophone
        self.autoOpenCamera = autoOpenCamera
        self.isAllMicrophoneDisabled = isAllMicrophoneDisabled
        self.isAllCameraDisabled = isAllCameraDisabled
        self.isAllScreenShareDisabled = isAllScreenShareDisabled
        self.isAllMessageDisabled = isAllMessageDisabled
    }
}

public struct RoomKitJoinOptions {
    public let password: String?
    public let autoOpenMicrophone: Bool
    public let autoOpenCamera: Bool

    public init(
        password: String? = nil,
        autoOpenMicrophone: Bool = false,
        autoOpenCamera: Bool = false
    ) {
        self.password = password
        self.autoOpenMicrophone = autoOpenMicrophone
        self.autoOpenCamera = autoOpenCamera
    }
}

public struct RoomKitScheduleOptions {
    public let defaultRoomName: String?

    public init(defaultRoomName: String? = nil) {
        self.defaultRoomName = defaultRoomName
    }
}

public enum RoomKitExitReason: String {
    case roomLeave = "roomLeave"
    case roomDismiss = "roomDismiss"
    case kickedOut = "kickedOut"
    case kickedOffline = "kickedOffline"
    case userSigExpired = "userSigExpired"
}

public struct RoomKitExitedPayload {
    public let roomID: String
    public let reason: RoomKitExitReason

    public init(roomID: String, reason: RoomKitExitReason) {
        self.roomID = roomID
        self.reason = reason
    }
}

public enum RoomKitEvent {
    case onRoomExited(RoomKitExitedPayload)
}

public enum RoomKitInterceptorAction: String {
    case startScreenShare = "startScreenShare"
}

public typealias RoomKitInterceptorHandler = () async -> Bool

public enum RoomKitTheme: String {
    case auto = "auto"
    case light = "light"
    case dark = "dark"
}

public struct RoomKitContact {
    public let userID: String
    public let userName: String?
    public let avatarUrl: String?

    public init(userID: String, userName: String? = nil, avatarUrl: String? = nil) {
        self.userID = userID
        self.userName = userName
        self.avatarUrl = avatarUrl
    }
}

public enum RoomKitShareLink {
    case url(String)
    case builder((_ roomID: String) -> String)
}

public enum RoomKitLanguage: String {
    case zhCN = "zh-CN"
    case enUS = "en-US"
}

public struct RoomKitUIConfig {
    public let theme: RoomKitTheme?
    public let language: RoomKitLanguage?
    public let shareLink: RoomKitShareLink?

    public init(
        theme: RoomKitTheme? = nil,
        language: RoomKitLanguage? = nil,
        shareLink: RoomKitShareLink? = nil
    ) {
        self.theme = theme
        self.language = language
        self.shareLink = shareLink
    }
}

@MainActor
open class RoomKitManager {

    open class func getInstance(credentials: RoomKitCredentials) -> RoomKitManager {
        RoomKitManagerImpl.getInstance(credentials: credentials)
    }

    open class func destroyInstance() {
        RoomKitManagerImpl.destroyInstance()
    }

    open func createAndJoin(roomID: String, options: RoomKitCreateOptions) async throws {
        fatalError(RoomKitManager.NOT_IMPLEMENTED)
    }

    open func join(roomID: String, options: RoomKitJoinOptions) async throws {
        fatalError(RoomKitManager.NOT_IMPLEMENTED)
    }

    open func schedule(roomID: String, options: RoomKitScheduleOptions = .init()) async throws {
        fatalError(RoomKitManager.NOT_IMPLEMENTED)
    }

    open func leave() async throws {
        fatalError(RoomKitManager.NOT_IMPLEMENTED)
    }

    open func end() async throws {
        fatalError(RoomKitManager.NOT_IMPLEMENTED)
    }

    open func setUIConfig(_ options: RoomKitUIConfig) {
        fatalError(RoomKitManager.NOT_IMPLEMENTED)
    }

    open func setContactList(_ contactList: [RoomKitContact]) {
        fatalError(RoomKitManager.NOT_IMPLEMENTED)
    }

    open var roomEventPublisher: PassthroughSubject<RoomKitEvent, Never> {
        fatalError(RoomKitManager.NOT_IMPLEMENTED)
    }

    @discardableResult
    open func onWill(_ action: RoomKitInterceptorAction, handler: @escaping RoomKitInterceptorHandler) -> () -> Void {
        fatalError(RoomKitManager.NOT_IMPLEMENTED)
    }

    private static let NOT_IMPLEMENTED = "RoomKit API is not implemented"
}
