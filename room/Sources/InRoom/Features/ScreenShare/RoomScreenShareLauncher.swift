import CoreFoundation
import UIKit
import ReplayKit
import AtomicXCore

public struct RoomScreenShareError: Error {
    public let code: Int
    public let message: String

    public static let notConfigured = RoomScreenShareError(
        code: 10001,
        message: "appGroup/preferredExtension is empty. Call RoomScreenShareLauncher.shared.configure(appGroup:preferredExtension:) before start."
    )
}

public final class RoomScreenShareLauncher {

    public static let shared = RoomScreenShareLauncher()
    private var appGroup: String?
    private var preferredExtension = ""

    private let deviceStore = DeviceStore.shared
    private var isBroadcastStarted = false
    private var isCapturing = false
    private var stopWorkItem: DispatchWorkItem?

    private static var broadcastStartedNotificationName: String {
        broadcastNotificationName(suffix: "screenShare.started")
    }

    private static var broadcastFinishedNotificationName: String {
        broadcastNotificationName(suffix: "screenShare.finished")
    }

    private static let darwinCallback: CFNotificationCallback = { _, observer, name, _, _ in
        guard let observer, let name else { return }
        let launcher = Unmanaged<RoomScreenShareLauncher>.fromOpaque(observer).takeUnretainedValue()
        let notificationName = name.rawValue as String
        DispatchQueue.main.async {
            if notificationName == RoomScreenShareLauncher.broadcastStartedNotificationName {
                launcher.handleBroadcastStarted()
            } else if notificationName == RoomScreenShareLauncher.broadcastFinishedNotificationName {
                launcher.handleBroadcastFinished()
            }
        }
    }

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleCapturedDidChange),
            name: UIScreen.capturedDidChangeNotification,
            object: nil
        )
        registerBroadcastNotifications()
    }

    public func configure(appGroup: String? = nil, preferredExtension: String) {
        self.appGroup = appGroup
        self.preferredExtension = preferredExtension
    }

    public func start() throws {
        guard #available(iOS 12.0, *) else { return }
        guard !preferredExtension.isEmpty else {
            throw RoomScreenShareError.notConfigured
        }
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = false
        for subview in picker.subviews {
            guard let button = subview as? UIButton else { continue }
            button.sendActions(for: .touchUpInside)
            break
        }
    }

    public func stop() {
        guard isCapturing else { return }
        stopWorkItem?.cancel()
        stopWorkItem = nil
        isCapturing = false
        deviceStore.stopScreenShare()
    }

    @objc private func handleCapturedDidChange() {
        guard #available(iOS 11.0, *) else { return }
        if UIScreen.main.isCaptured && isBroadcastStarted {
            stopWorkItem?.cancel()
            stopWorkItem = nil
        } else {
            scheduleStop()
        }
    }

    private func handleBroadcastStarted() {
        stopWorkItem?.cancel()
        stopWorkItem = nil
        isBroadcastStarted = true
        guard !isCapturing else { return }
        isCapturing = true
        deviceStore.startScreenShare(appGroup: appGroup ?? "")
    }

    private func handleBroadcastFinished() {
        isBroadcastStarted = false
        scheduleStop()
    }

    private func registerBroadcastNotifications() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        for name in [Self.broadcastStartedNotificationName, Self.broadcastFinishedNotificationName] {
            CFNotificationCenterAddObserver(
                center,
                observer,
                Self.darwinCallback,
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
    }

    private func scheduleStop() {
        guard isCapturing else { return }
        stopWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.isCapturing else { return }
            if !self.isBroadcastStarted || !UIScreen.main.isCaptured {
                self.stop()
            }
        }
        stopWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.STOP_DEBOUNCE, execute: workItem)
    }

    private static func broadcastNotificationName(suffix: String) -> String {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.tencentcloud.tuikit.room"
        return "\(bundleID).\(suffix)"
    }
}

private extension RoomScreenShareLauncher {
    static let STOP_DEBOUNCE: TimeInterval = 1.5
}
