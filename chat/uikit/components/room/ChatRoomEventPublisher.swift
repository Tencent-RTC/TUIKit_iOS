import UIKit

public enum ChatRoomBehavior: String {
    case createAndJoin = "createAndJoin"
    case join = "join"
    case attachToJoinedRoom = "attachToJoinedRoom"
}

internal enum ChatRoomParticipantStatus {
    case calling
    case disconnected
}

public enum ChatRoomEventPublisher {
    public static let openMeetingEvent = Notification.Name("tuiroomkit.openMeeting")
    public static let roomIDKey = "roomId"
    public static let titleKey = "title"
    public static let behaviorKey = "behavior"
    public static let provideViewKey = "provideView"

    private static var meetingControllerFactory: ((String, String, ChatRoomBehavior) -> UIViewController)?

    public static func registerMeetingController(_ factory: @escaping (String, String, ChatRoomBehavior) -> UIViewController) {
        precondition(Thread.isMainThread)
        meetingControllerFactory = factory
    }

    internal static func makeMeetingController(roomID: String, title: String, behavior: ChatRoomBehavior) -> UIViewController? {
        meetingControllerFactory?(roomID, title, behavior)
    }

    internal static func requestMeetingView(roomID: String, title: String, behavior: ChatRoomBehavior,
                                            host: UIViewController) -> UIView? {
        guard Thread.isMainThread else { return nil }
        let request = ChatRoomViewRequest()
        NotificationCenter.default.post(name: openMeetingEvent, object: host, userInfo: [
            roomIDKey: roomID,
            titleKey: title,
            behaviorKey: behavior.rawValue,
            provideViewKey: request.provideView,
        ])
        return request.finish()
    }
}

private final class ChatRoomViewRequest {
    private var pending = true
    private var meetingView: UIView?

    fileprivate func provideView(_ makeView: () -> UIView) {
        guard Thread.isMainThread, pending else { return }
        pending = false
        meetingView = makeView()
    }

    fileprivate func finish() -> UIView? {
        pending = false
        defer { meetingView = nil }
        return meetingView
    }
}

internal final class ChatMeetingParticipantStatusOverlay: UIView {
    private let status: ChatRoomParticipantStatus
    private let dots = (0..<3).map { _ in CALayer() }
    private let handset = UIImageView(image: UIImage(systemName: "phone.down.fill")?.withRenderingMode(.alwaysTemplate))

    internal init(status: ChatRoomParticipantStatus, cornerRadius: CGFloat) {
        self.status = status
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        backgroundColor = UIColor(white: 0, alpha: 0.45)
        layer.cornerRadius = cornerRadius
        switch status {
        case .calling:
            for dot in dots {
                dot.backgroundColor = UIColor.white.cgColor
                layer.addSublayer(dot)
            }
        case .disconnected:
            handset.tintColor = .white
            handset.contentMode = .scaleAspectFit
            addSubview(handset)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        guard status == .calling else {
            let size = side / 2
            handset.frame = CGRect(x: bounds.midX - size / 2, y: bounds.midY - size / 2, width: size, height: size)
            return
        }
        let radius = side / 20
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, dot) in dots.enumerated() {
            dot.frame = CGRect(x: bounds.midX + CGFloat(index - 1) * side / 6 - radius,
                               y: bounds.midY - radius, width: radius * 2, height: radius * 2)
            dot.cornerRadius = radius
        }
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard status == .calling else { return }
        for (index, dot) in dots.enumerated() {
            dot.removeAnimation(forKey: "pulse")
            guard window != nil, !UIAccessibility.isReduceMotionEnabled else { continue }
            let pulse = CAKeyframeAnimation(keyPath: "opacity")
            pulse.values = [0.35, 1, 0.35, 0.35]
            pulse.keyTimes = [0, 0.16, 0.33, 1]
            pulse.duration = 1
            pulse.beginTime = dot.convertTime(CACurrentMediaTime(), from: nil) - Double(index) / 3
            pulse.repeatCount = .infinity
            dot.add(pulse, forKey: "pulse")
        }
    }
}
