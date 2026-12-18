import UIKit
import Combine
import AtomicXCore
import ImSDK_Plus

internal final class ChatMeetingCoordinator: NSObject, V2TIMGroupListener, V2TIMAdvancedMsgListener {
    internal static let shared = ChatMeetingCoordinator()
    internal var isRegistered: Bool { registered }
    internal let changes = PassthroughSubject<String, Never>()

    internal final class Session {
        internal var message: ChatMeetingMessage
        internal let createsRoom: Bool
        internal let attachesToJoinedRoom: Bool
        internal var joined = false
        internal var joinedAt: TimeInterval?
        internal var announced = false
        internal var sending = false
        internal var announcementAttempted = false
        internal var announcementFailed = false
        internal var announcementPresentationWork: DispatchWorkItem?
        internal var endedConfirmed = false
        internal var endedAfterLastLeave = false
        internal var lastOwnerID = ""
        internal var lastParticipantCount: Int?
        internal var participantIDs = Set<String>()
        internal var callingParticipants: [ChatMeetingPerson] = []
        internal var outgoingInvitations: [String: UUID] = [:]
        internal var inactiveParticipants: [ChatMeetingPerson] = []
        internal var observedInRoomIDs = Set<String>()
        internal weak var inviteController: ChatMeetingInviteController?
        internal var subscriptions = Set<AnyCancellable>()
        internal var navigation: ChatMeetingNavigationController?
        internal weak var sourceWindow: UIWindow?
        internal var floatingView: ChatMeetingFloatingView?

        internal init(message: ChatMeetingMessage, createsRoom: Bool, attachesToJoinedRoom: Bool = false) {
            self.message = message
            self.createsRoom = createsRoom
            self.attachesToJoinedRoom = attachesToJoinedRoom
            announced = !createsRoom
        }
    }

    internal final class IncomingInvitation {
        internal let message: ChatMeetingMessage
        internal let room: RoomInfo
        internal let caller: RoomUser
        internal let account: String
        internal let expiresAt: TimeInterval
        internal var controller: ChatMeetingIncomingController?
        internal var window: UIWindow?
        internal weak var sourceWindow: UIWindow?

        internal init(message: ChatMeetingMessage, room: RoomInfo, caller: RoomUser, account: String, expiresAt: TimeInterval) {
            self.message = message
            self.room = room
            self.caller = caller
            self.account = account
            self.expiresAt = expiresAt
        }
    }

    internal final class PushInvitation {
        internal let payload: ChatMeetingPushInvitation
        internal let accountID: String?
        internal let expiresAt = ProcessInfo.processInfo.systemUptime + TimeInterval(ChatMeetingCoordinator.invitationTimeout)
        internal var responding = false
        internal var controller: ChatMeetingIncomingController?
        internal var window: UIWindow?
        internal weak var sourceWindow: UIWindow?

        internal init(payload: ChatMeetingPushInvitation, accountID: String?) {
            self.payload = payload
            self.accountID = accountID
        }
    }

    internal static let invitationTimeout = 45
    internal var pushInvitation: PushInvitation?
    internal var deferredInvitation: IncomingInvitation?
    internal var incomingInvitation: IncomingInvitation?
    internal var session: Session?
    internal var knownMeetings: [String: ChatMeetingMessage] = [:]
    internal var snapshots: [String: ChatMeetingSnapshot] = [:]
    internal var attendance: [String: [String]] = [:]
    internal var attendanceRequests: [String: Date] = [:]
    internal var syncedAttendance = Set<String>()
    internal var attendancePublishers: [String: String] = [:]
    internal private(set) var accountGeneration = UUID()
    internal var lastRefresh: [String: Date] = [:]
    internal var roomQueries: [String: UUID] = [:]
    internal static let roomQueryTimeout: TimeInterval = 10
    internal var ended = Set<String>()
    internal var notified = Set<String>()
    private var subscriptions = Set<AnyCancellable>()
    internal private(set) var account = ""
    internal var operationID: UUID?
    private var registered = false
    internal let profileLookup = ChatMeetingProfileLookup()
    internal let groupStateSync = ChatMeetingGroupStateSync()
    internal static let groupHeartbeatInterval: TimeInterval = 10
    internal static let profileCacheLifetime: TimeInterval = 300
    internal static let profileRetryDelay: TimeInterval = 30

    private override init() { super.init() }

    internal func register() {
        guard !registered else {
            return
        }
        registered = true
        registerMeetingMessages()
        configureCallAvailability()
        observeRoomAndLogin()
        observePresentation()
    }

    private func registerMeetingMessages() {
        V2TIMManager.sharedInstance().addGroupListener(listener: self)
        V2TIMManager.sharedInstance().addAdvancedMsgListener(listener: self)
        MessageListHelper.registerCustomMessageCell(
            businessID: ChatMeetingMessage.invitationID,
            summaryProvider: { payload in
                ChatMeetingMessage.decode(payload.customData).map { "[\(meetingText("Meeting"))] \($0.title)" }
            }, makeContentView: { ChatMeetingCardView() }
        )
        MessageListHelper.registerCustomSystemMessage(businessID: ChatMeetingMessage.endedID) { payload in
            ChatMeetingMessage.decode(payload.customData).map {
                String(format: meetingText("EndedFormat"), $0.title)
            }
        }
    }

    private func configureCallAvailability() {
        ChatCallEventPublisher.canStartCall = { [weak self] in
            guard let self else {
                return true
            }
            guard self.session == nil, self.incomingInvitation == nil, self.operationID == nil,
                  RoomStore.shared.state.value.currentRoom == nil else {
                WindowToastManager.shared.error(meetingText("Busy"), duration: 1.5)
                return false
            }
            return true
        }
    }

    private func observeRoomAndLogin() {
        LoginStore.shared.state.subscribe()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                self?.synchronizeAccount(state)
                if state.loginStatus == .logined { self?.resumeIncomingInvitation() }
            }.store(in: &subscriptions)
        RoomStore.shared.state.subscribe(StatePublisherSelector(keyPath: \.currentRoom))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] room in self?.roomChanged(room) }
            .store(in: &subscriptions)
        RoomStore.shared.roomEventPublisher.receive(on: DispatchQueue.main)
            .sink { [weak self] event in self?.handleRoomEvent(event) }
            .store(in: &subscriptions)
        CallStore.shared.callEventPublisher.receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                if case .onCallReceived = event, let self,
                   self.session != nil || self.incomingInvitation != nil {
                    CallStore.shared.reject(completion: nil)
                }
            }.store(in: &subscriptions)
    }

    private func observePresentation() {
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .merge(with: NotificationCenter.default.publisher(for: UIScene.didActivateNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                if let current = self.session { self.showAnnouncementFailure(current) }
                self.resumeIncomingInvitation()
            }.store(in: &subscriptions)
        changes.sink { [weak self] _ in self?.updateIncomingDetails() }.store(in: &subscriptions)
    }

    internal func synchronizeAccount(_ state: LoginState) {
        let userID = state.loginUserInfo?.userID ?? ""
        let next = state.loginStatus == .logined && !userID.isEmpty
            ? "\(LoginStore.shared.sdkAppID):\(userID)" : ""
        if state.loginStatus != .logined { deferredInvitation = nil }
        if next != account {
            let candidate = account.isEmpty && deferredInvitation?.account == next ? deferredInvitation : nil
            let pendingPush = account.isEmpty && !next.isEmpty &&
                (pushInvitation?.accountID == nil || pushInvitation?.accountID == userID) ? pushInvitation : nil
            resetAccount(next)
            deferredInvitation = candidate
            pushInvitation = pendingPush
        }
    }

    internal func canEnter(accepting invitation: IncomingInvitation? = nil) -> Bool {
        let state = LoginStore.shared.state.value
        synchronizeAccount(state)
        guard state.loginStatus == .logined else {
            WindowToastManager.shared.error(meetingText("LoginRequired"), duration: 1.5)
            return false
        }
        guard !account.isEmpty else {
            WindowToastManager.shared.error(meetingText("LoginInfoLoading"), duration: 1.5)
            return false
        }
        guard session == nil, incomingInvitation === invitation, operationID == nil,
              RoomStore.shared.state.value.currentRoom == nil, CallStore.shared.state.value.selfInfo.status == .none else {
            WindowToastManager.shared.error(meetingText("Busy"), duration: 1.5)
            return false
        }
        return true
    }

    private func resetAccount(_ next: String) {
        accountGeneration = UUID()
        deferredInvitation = nil
        clearIncomingInvitation()
        clearPushInvitation()
        groupStateSync.reset()
        profileLookup.reset()
        knownMeetings.removeAll()
        operationID = nil
        if let current = session {
            closeSessionPresentation(current, animated: false)
            session = nil
        }
        account = next
        snapshots.removeAll()
        attendance.removeAll()
        attendanceRequests.removeAll()
        syncedAttendance.removeAll()
        attendancePublishers.removeAll()
        roomQueries.removeAll()
        lastRefresh.removeAll()
        notified.removeAll()
        ended = Set(UserDefaults.standard.stringArray(forKey: "demo.meeting.ended." + next) ?? [])
        changes.send("")
    }
}
