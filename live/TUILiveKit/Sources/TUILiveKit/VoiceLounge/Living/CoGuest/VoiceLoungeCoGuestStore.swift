import AVFoundation
import AtomicXCore
import Combine
import Foundation
import UIKit

@MainActor final class VoiceLoungeCoGuestStore {
    enum InvitationEvent { case received, cancelled }

    var onMicOpenRequested: (() -> Void)?
    var onMicrophoneDenied: (() -> Void)?

    var invitationEvents: AnyPublisher<InvitationEvent, Never> { invitationSubject.eraseToAnyPublisher() }
    var changes: AnyPublisher<Void, Never> { changeSubject.eraseToAnyPublisher() }
    var audienceSentApplicationSeatIndex: Int? { pendingApplicationSeatIndex }
    var voiceAvatar: [String: String] { voiceAvatarKeysByUserID }
    var isOnSeat: Bool {
        guard isCurrentSession, role == .audience else { return false }
        let userID = selfUserID
        return !userID.isEmpty
            && CoGuestStore.create(liveID: liveID).state.value.connected.contains { $0.userID == userID }
    }

    private let liveID: String
    private let role: VoiceLoungeRole
    private let invitationSubject = PassthroughSubject<InvitationEvent, Never>()
    private let changeSubject = PassthroughSubject<Void, Never>()
    private var cancellables = Set<AnyCancellable>()
    private var sessionID: Int?
    private var pendingApplicationSeatIndex: Int?
    private var applicationGeneration = 0
    private var isRequestingApplicationPermission = false
    private var isLeavingSeat = false
    private var leaveGeneration = 0
    private var microphoneGeneration = 0
    private var audienceReceivedInvitationHostID: String?
    private var isAcceptingInvitation = false
    private var hostActionInFlightUserIDs = Set<String>()
    private var hostSentInvitationSeats: [String: Int] = [:]
    private var autoCancelAttemptedUserIDs = Set<String>()
    private var cancelledInviteesStillListed = Set<String>()
    private var voiceAvatarKeysByUserID: [String: String] = [:]
    private var selfFaceKey: String?
    private var shouldSendSelfVoiceAvatar = false
    private var lastFaceReplyAt: TimeInterval = 0

    private var selfUserID: String { LoginStore.shared.state.value.loginUserInfo?.userID ?? "" }
    private var isCurrentSession: Bool { sessionID != nil && Self.currentSessionID == sessionID }

    private static var lastSessionID = 0
    private static var currentSessionID: Int?
    private static let applyTimeout: TimeInterval = 60
    private static let inviteTimeout: TimeInterval = 30
    private static let seatOccupiedErrorCode = 100_210
    private static let micOpenBusinessID = "vl_mic_open"
    private static let voiceFaceBusinessID = "vl_voice_face"
    private static let voiceFaceRequestBusinessID = "vl_voice_face_req"
    private static let voiceFaceSyncDelay: TimeInterval = 1
    private static let voiceFaceReplyThrottle: TimeInterval = 1.5

    init(liveID: String, role: VoiceLoungeRole) {
        self.liveID = liveID
        self.role = role
    }

    // MARK: Session

    func activate() {
        guard !liveID.isEmpty, sessionID == nil else { return }
        Self.lastSessionID += 1
        let sessionID = Self.lastSessionID
        self.sessionID = sessionID
        Self.currentSessionID = sessionID
        let store = CoGuestStore.create(liveID: liveID)

        switch role {
        case .audience:
            let userID = selfUserID
            store.state.subscribe().map { state in !userID.isEmpty && state.connected.contains { $0.userID == userID } }
                .removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] onSeat in
                    guard let self, self.isCurrentSession(sessionID) else { return }
                    if onSeat { self.isAcceptingInvitation = false }
                    if onSeat, self.pendingApplicationSeatIndex != nil {
                        self.clearApplication()
                    } else {
                        self.changeSubject.send()
                    }
                }.store(in: &cancellables)
            store.guestEventPublisher.receive(on: DispatchQueue.main).sink { [weak self] event in
                guard let self, self.isCurrentSession(sessionID) else { return }
                self.handleGuestEvent(event)
            }.store(in: &cancellables)
        case .host: subscribeHost(sessionID: sessionID, store: store)
        }

        subscribeCustomMessages(sessionID: sessionID)

        if let key = selfFaceKey {
            if !selfUserID.isEmpty { voiceAvatarKeysByUserID[selfUserID] = key }
            shouldSendSelfVoiceAvatar = true
            sendSelfVoiceFace()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.voiceFaceSyncDelay) { [weak self] in
            guard let self, self.isCurrentSession(sessionID) else { return }
            BarrageStore.create(liveID: self.liveID).sendCustomMessage(
                businessID: Self.voiceFaceRequestBusinessID, data: "{}", completion: nil)
        }
    }

    func refreshHostSession() {
        guard let sessionID, isCurrentSession, role == .host else { return }
        cancellables.removeAll()
        subscribeHost(sessionID: sessionID, store: CoGuestStore.create(liveID: liveID))
        subscribeCustomMessages(sessionID: sessionID)
    }

    private func subscribeHost(sessionID: Int, store: CoGuestStore) {
        store.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self, self.isCurrentSession(sessionID) else { return }
            self.cancelledInviteesStillListed.formIntersection(state.invitees.map(\.userID))
            self.cancelInvitationsForOccupiedSeats()
            self.changeSubject.send()
        }.store(in: &cancellables)
        LiveSeatStore.create(liveID: liveID).state.subscribe().map { Self.occupiedSeats($0.seatList) }
            .removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in
                guard let self, self.isCurrentSession(sessionID) else { return }
                self.cancelInvitationsForOccupiedSeats()
            }.store(in: &cancellables)
        store.hostEventPublisher.receive(on: DispatchQueue.main).sink { [weak self] event in
            guard let self, self.isCurrentSession(sessionID) else { return }
            self.handleHostEvent(event)
        }.store(in: &cancellables)
    }

    private func subscribeCustomMessages(sessionID: Int) {
        BarrageStore.create(liveID: liveID).CustomMessageEventPublisher.receive(on: DispatchQueue.main).sink {
            [weak self] event in
            guard let self, self.isCurrentSession(sessionID), case .customMessageReceived(let barrage) = event else {
                return
            }
            self.handleCustomMessage(barrage)
        }.store(in: &cancellables)
    }

    func deactivate(roomEnded: Bool = false) {
        let wasCurrentSession = isCurrentSession
        let shouldCleanUpRoom = wasCurrentSession && !roomEnded
        let shouldDisconnect = shouldCleanUpRoom && isOnSeat
        sessionID = nil
        cancellables.removeAll()
        if wasCurrentSession { Self.currentSessionID = nil }

        if role == .audience, wasCurrentSession {
            if shouldCleanUpRoom {
                let store = CoGuestStore.create(liveID: liveID)
                if shouldDisconnect {
                    store.disConnect(completion: nil)
                } else if pendingApplicationSeatIndex != nil {
                    store.cancelApplication(completion: nil)
                }
                if let inviterID = audienceReceivedInvitationHostID {
                    store.rejectInvitation(inviterID: inviterID, completion: nil)
                }
            }
            DeviceStore.shared.closeLocalMicrophone()
        }
        if shouldCleanUpRoom, selfFaceKey != nil, let payload = voiceFacePayload(nil) {
            BarrageStore.create(liveID: liveID).sendCustomMessage(
                businessID: Self.voiceFaceBusinessID, data: payload, completion: nil)
        }

        pendingApplicationSeatIndex = nil
        isRequestingApplicationPermission = false
        isLeavingSeat = false
        leaveGeneration += 1
        audienceReceivedInvitationHostID = nil
        isAcceptingInvitation = false
        hostActionInFlightUserIDs.removeAll()
        hostSentInvitationSeats.removeAll()
        autoCancelAttemptedUserIDs.removeAll()
        cancelledInviteesStillListed.removeAll()
        voiceAvatarKeysByUserID.removeAll()
        selfFaceKey = nil
        shouldSendSelfVoiceAvatar = false
        lastFaceReplyAt = 0
        changeSubject.send()
    }

    private func isCurrentSession(_ sessionID: Int) -> Bool { self.sessionID == sessionID && isCurrentSession }

    // MARK: Audience

    var canApplyForSeat: Bool {
        isCurrentSession && role == .audience && !isOnSeat && pendingApplicationSeatIndex == nil
            && !isRequestingApplicationPermission && !isAcceptingInvitation
    }

    func applyForSeat(seatIndex: Int, validateTarget: @escaping () -> Bool) {
        guard let sessionID, canApplyForSeat, !showHostInvitationIfPending(), validateTarget() else { return }
        isRequestingApplicationPermission = true
        applicationGeneration += 1
        let generation = applicationGeneration
        VoiceLoungeMicrophonePermission.request(
            onGranted: { [weak self] in
                guard let self, self.isCurrentSession(sessionID), self.applicationGeneration == generation else {
                    return
                }
                self.isRequestingApplicationPermission = false
                guard self.canApplyForSeat, !self.showHostInvitationIfPending(), validateTarget() else { return }
                self.sendSeatApplication(seatIndex)
            },
            onDenied: { [weak self] in
                guard let self, self.isCurrentSession(sessionID), self.applicationGeneration == generation else {
                    return
                }
                self.isRequestingApplicationPermission = false
                guard self.canApplyForSeat, !self.showHostInvitationIfPending() else { return }
                self.onMicrophoneDenied?()
            })
    }

    func cancelApplication() {
        guard isCurrentSession, !isOnSeat, pendingApplicationSeatIndex != nil else { return }
        CoGuestStore.create(liveID: liveID).cancelApplication(completion: nil)
        clearApplication()
    }

    func leaveSeat() {
        guard let sessionID, isOnSeat, !isLeavingSeat else { return }
        isLeavingSeat = true
        leaveGeneration += 1
        let generation = leaveGeneration
        CoGuestStore.create(liveID: liveID).disConnect { [weak self] result in
            Task { @MainActor in
                guard let self, self.isCurrentSession(sessionID), self.leaveGeneration == generation else { return }
                self.isLeavingSeat = false
                switch result {
                case .success: self.closeMicrophone()
                case .failure(let error): LiveToast.show(VoiceLoungeErrorText.coGuest(error))
                }
            }
        }
    }

    func acceptInvitation() {
        guard let sessionID, isCurrentSession, !isOnSeat, !isAcceptingInvitation,
            let inviterID = audienceReceivedInvitationHostID
        else { return }
        isAcceptingInvitation = true
        audienceReceivedInvitationHostID = nil
        if isRequestingApplicationPermission {
            isRequestingApplicationPermission = false
            applicationGeneration += 1
        }
        cancelApplication()
        microphoneGeneration += 1
        let generation = microphoneGeneration
        CoGuestStore.create(liveID: liveID).acceptInvitation(inviterID: inviterID) { [weak self] result in
            Task { @MainActor in
                guard let self, self.isCurrentSession(sessionID), self.microphoneGeneration == generation else {
                    return
                }
                switch result {
                case .success: self.openMicrophone()
                case .failure(let error):
                    self.isAcceptingInvitation = false
                    LiveToast.show(VoiceLoungeErrorText.coGuest(error))
                }
            }
        }
    }

    func rejectInvitation() {
        guard isCurrentSession, let inviterID = audienceReceivedInvitationHostID else { return }
        audienceReceivedInvitationHostID = nil
        CoGuestStore.create(liveID: liveID).rejectInvitation(inviterID: inviterID, completion: nil)
    }

    @discardableResult func showHostInvitationIfPending() -> Bool {
        guard isCurrentSession, audienceReceivedInvitationHostID != nil, !isOnSeat else { return false }
        invitationSubject.send(.received)
        return true
    }

    private func sendSeatApplication(_ seatIndex: Int) {
        guard let sessionID, isCurrentSession, !isOnSeat else { return }
        pendingApplicationSeatIndex = seatIndex
        applicationGeneration += 1
        let generation = applicationGeneration
        changeSubject.send()
        CoGuestStore.create(liveID: liveID).applyForSeat(
            seatIndex: seatIndex, timeout: Self.applyTimeout, extraInfo: "{\"mediaType\":\"audio\"}"
        ) { [weak self] result in
            Task { @MainActor in
                guard let self, self.isCurrentSession(sessionID), self.applicationGeneration == generation,
                    !self.isOnSeat, case .failure(let error) = result
                else { return }
                LiveKitLog.error(
                    "[VoiceLoungeCoGuest] applyForSeat failed: code=\(error.code), message=\(error.message)")
                self.clearApplication()
                LiveToast.show(VoiceLoungeErrorText.coGuestApply(error))
            }
        }
    }

    private func clearApplication() {
        guard pendingApplicationSeatIndex != nil else { return }
        pendingApplicationSeatIndex = nil
        applicationGeneration += 1
        changeSubject.send()
    }

    private func handleGuestEvent(_ event: GuestEvent) {
        switch event {
        case .onGuestApplicationResponded(let isAccept, _):
            if isAccept {
                openMicrophone()
            } else {
                guard let seatIndex = pendingApplicationSeatIndex else { return }
                clearApplication()
                let isSeatTaken =
                    seatIndex >= 0
                    && LiveSeatStore.create(liveID: liveID).state.value.seatList.contains {
                        $0.index == seatIndex && !$0.userInfo.userID.isEmpty && $0.userInfo.userID != selfUserID
                    }
                LiveToast.show(isSeatTaken ? .seatTakenReapply : .rejected)
            }
        case .onGuestApplicationNoResponse(let reason):
            clearApplication()
            LiveToast.show(reason == .alreadySeated ? .alreadySeated : .applyTimeout)
        case .onKickedOffSeat:
            isAcceptingInvitation = false
            closeMicrophone()
            clearApplication()
            LiveToast.show(.kickedOff)
        case .onHostInvitationReceived(let hostUser):
            guard !isOnSeat, !hostUser.userID.isEmpty else { return }
            audienceReceivedInvitationHostID = hostUser.userID
            invitationSubject.send(.received)
        case .onHostInvitationCancelled(let hostUser):
            guard audienceReceivedInvitationHostID == hostUser.userID else { return }
            audienceReceivedInvitationHostID = nil
            invitationSubject.send(.cancelled)
        @unknown default: break
        }
    }

    // MARK: Host

    func isHostActionInFlight(userID: String) -> Bool { hostActionInFlightUserIDs.contains(userID) }

    func isSeatInviting(_ seatIndex: Int) -> Bool {
        guard isCurrentSession else { return false }
        return CoGuestStore.create(liveID: liveID).state.value.invitees.contains {
            hostSentInvitationSeats[$0.userID] == seatIndex
        }
    }

    func inviteToSeat(userID: String, seatIndex: Int) {
        guard isCurrentSession, role == .host,
            !CoGuestStore.create(liveID: liveID).state.value.invitees.contains(where: { $0.userID == userID })
        else { return }
        runHostAction(
            userID: userID,
            didFinish: { owner, result in
                if case .failure = result { owner.hostSentInvitationSeats.removeValue(forKey: userID) }
            }
        ) { store, completion in
            self.autoCancelAttemptedUserIDs.remove(userID)
            self.hostSentInvitationSeats[userID] = seatIndex
            store.inviteToSeat(
                userID: userID, seatIndex: seatIndex, timeout: Self.inviteTimeout, extraInfo: nil,
                completion: completion)
        }
    }

    func cancelInvitation(userID: String, automatic: Bool = false) {
        guard !cancelledInviteesStillListed.contains(userID) else { return }
        runHostAction(
            userID: userID, showError: !automatic,
            didFinish: { owner, result in
                switch result {
                case .success:
                    owner.hostSentInvitationSeats.removeValue(forKey: userID)
                    owner.autoCancelAttemptedUserIDs.remove(userID)
                    if CoGuestStore.create(liveID: owner.liveID).state.value.invitees.contains(where: {
                        $0.userID == userID
                    }) {
                        owner.cancelledInviteesStillListed.insert(userID)
                    }
                case .failure(let error) where automatic:
                    LiveKitLog.warn(
                        "[VoiceLoungeCoGuest] auto cancel invitation failed: code=\(error.code), message=\(error.message)"
                    )
                case .failure: break
                }
            }
        ) { store, completion in
            if automatic { self.autoCancelAttemptedUserIDs.insert(userID) }
            store.cancelInvitation(inviteeID: userID, completion: completion)
        }
    }

    func acceptApplication(userID: String) {
        runHostAction(
            userID: userID,
            didFinish: { owner, result in
                if case .failure(let error) = result, error.code == Self.seatOccupiedErrorCode {
                    CoGuestStore.create(liveID: owner.liveID).rejectApplication(userID: userID, completion: nil)
                }
            }
        ) { store, completion in store.acceptApplication(userID: userID, completion: completion) }
    }

    func rejectApplication(userID: String) {
        runHostAction(userID: userID) { store, completion in
            store.rejectApplication(userID: userID, completion: completion)
        }
    }

    private func runHostAction(
        userID: String, showError: Bool = true,
        didFinish: ((VoiceLoungeCoGuestStore, Result<Void, ErrorInfo>) -> Void)? = nil,
        action: (CoGuestStore, @escaping CompletionClosure) -> Void
    ) {
        guard let sessionID, isCurrentSession, role == .host, !userID.isEmpty,
            hostActionInFlightUserIDs.insert(userID).inserted
        else { return }
        action(CoGuestStore.create(liveID: liveID)) { [weak self] result in
            Task { @MainActor in
                guard let self, self.isCurrentSession(sessionID) else { return }
                self.hostActionInFlightUserIDs.remove(userID)
                didFinish?(self, result)
                if showError, case .failure(let error) = result { LiveToast.show(VoiceLoungeErrorText.coGuest(error)) }
                self.cancelInvitationsForOccupiedSeats()
                self.changeSubject.send()
            }
        }
        changeSubject.send()
    }

    private func cancelInvitationsForOccupiedSeats() {
        guard !hostSentInvitationSeats.isEmpty else { return }
        let occupied = Self.occupiedSeats(LiveSeatStore.create(liveID: liveID).state.value.seatList)
        for invitee in CoGuestStore.create(liveID: liveID).state.value.invitees {
            let userID = invitee.userID
            guard !isHostActionInFlight(userID: userID), !autoCancelAttemptedUserIDs.contains(userID),
                let index = hostSentInvitationSeats[userID], index >= 0, let occupant = occupied[index],
                occupant != userID
            else { continue }
            cancelInvitation(userID: userID, automatic: true)
        }
    }

    private nonisolated static func occupiedSeats(_ seats: [SeatInfo]) -> [Int: String] {
        var occupied: [Int: String] = [:]
        for seat in seats where !seat.userInfo.userID.isEmpty { occupied[seat.index] = seat.userInfo.userID }
        return occupied
    }

    private func handleHostEvent(_ event: HostEvent) {
        switch event {
        case .onHostInvitationResponded(let isAccept, let user):
            if !isAccept { LiveToast.show(.inviteRejected(Self.displayName(user))) }
        case .onHostInvitationNoResponse(let user, _): LiveToast.show(.inviteTimeout(Self.displayName(user)))
        default: break
        }
    }

    private static func displayName(_ user: LiveUserInfo) -> String {
        user.userName.isEmpty ? user.userID : user.userName
    }

    // MARK: Microphone

    func openMicrophone() {
        guard let sessionID, isCurrentSession else { return }
        requestMicrophonePermission(sessionID: sessionID, microphoneGeneration: microphoneGeneration) { _ in
            DeviceStore.shared.openLocalMicrophone(completion: nil)
        }
    }

    private func closeMicrophone() {
        microphoneGeneration += 1
        DeviceStore.shared.closeLocalMicrophone()
    }

    private func requestMicrophonePermission(
        sessionID: Int, microphoneGeneration: Int? = nil, onGranted: @escaping (VoiceLoungeCoGuestStore) -> Void
    ) {
        VoiceLoungeMicrophonePermission.request(
            onGranted: { [weak self] in
                guard let self, self.isCurrentSession(sessionID),
                    microphoneGeneration == nil || self.microphoneGeneration == microphoneGeneration
                else { return }
                onGranted(self)
            },
            onDenied: { [weak self] in
                guard let self, self.isCurrentSession(sessionID),
                    microphoneGeneration == nil || self.microphoneGeneration == microphoneGeneration
                else { return }
                self.onMicrophoneDenied?()
            })
    }

    func requestOpenMicrophone(userID: String) {
        guard isCurrentSession, role == .host, !userID.isEmpty, let payload = Self.encode(["user": userID]) else {
            return
        }
        BarrageStore.create(liveID: liveID).sendCustomMessage(
            businessID: Self.micOpenBusinessID, data: payload, completion: nil)
    }

    private func handleMicOpenRequest(_ barrage: Barrage) {
        guard isOnSeat, (Self.parse(barrage.data)?["user"] as? String) == selfUserID else { return }
        onMicOpenRequested?()
    }

    // MARK: Voice Avatar

    func updateSelfVoiceFace(_ key: String?) {
        guard selfFaceKey != key || shouldSendSelfVoiceAvatar else { return }
        selfFaceKey = key
        shouldSendSelfVoiceAvatar = true
        let userID = selfUserID
        if !userID.isEmpty { updateVoiceFace(userID: userID, key: key) }
        sendSelfVoiceFace()
    }

    private func sendSelfVoiceFace() {
        guard let sessionID, isCurrentSession, shouldSendSelfVoiceAvatar, let payload = voiceFacePayload(selfFaceKey)
        else { return }
        shouldSendSelfVoiceAvatar = false
        let key = selfFaceKey
        BarrageStore.create(liveID: liveID).sendCustomMessage(businessID: Self.voiceFaceBusinessID, data: payload) {
            [weak self] result in
            Task { @MainActor in
                guard let self, self.isCurrentSession(sessionID), self.selfFaceKey == key,
                    case .failure(let error) = result
                else { return }
                LiveKitLog.warn("[VoiceLoungeCoGuest] send voice face failed: code=\(error.code)")
                self.shouldSendSelfVoiceAvatar = true
            }
        }
    }

    private func voiceFacePayload(_ key: String?) -> String? {
        let userID = selfUserID
        guard !userID.isEmpty else { return nil }
        return Self.encode(["u": userID, "k": key ?? "", "i": VoiceFace.aiIndex(key)])
    }

    private func handleVoiceFace(_ barrage: Barrage) {
        guard let json = Self.parse(barrage.data) else { return }
        let userID = (json["u"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? barrage.sender.userID
        guard !userID.isEmpty, userID != selfUserID else { return }
        let key: String?
        if let value = json["k"] as? String {
            key = value.isEmpty ? nil : value
        } else {
            key = VoiceFace.fromAIIndex((json["i"] as? Int) ?? -1)
        }
        updateVoiceFace(userID: userID, key: key)
    }

    private func updateVoiceFace(userID: String, key: String?) {
        guard voiceAvatarKeysByUserID[userID] != key else { return }
        voiceAvatarKeysByUserID[userID] = key
        changeSubject.send()
    }

    private func handleVoiceFaceRequest(_ barrage: Barrage) {
        guard barrage.sender.userID != selfUserID, selfFaceKey != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFaceReplyAt >= Self.voiceFaceReplyThrottle else { return }
        lastFaceReplyAt = now
        shouldSendSelfVoiceAvatar = true
        sendSelfVoiceFace()
    }

    // MARK: Custom Messages

    private func handleCustomMessage(_ barrage: Barrage) {
        switch (role, barrage.businessID) {
        case (.audience, Self.micOpenBusinessID): handleMicOpenRequest(barrage)
        case (_, Self.voiceFaceBusinessID): handleVoiceFace(barrage)
        case (_, Self.voiceFaceRequestBusinessID): handleVoiceFaceRequest(barrage)
        default: break
        }
    }

    private static func parse(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func encode(_ payload: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

@MainActor enum VoiceLoungeMicrophonePermission {
    static func request(onGranted: @escaping @MainActor () -> Void, onDenied: @escaping @MainActor () -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: onGranted()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                Task { @MainActor in granted ? onGranted() : onDenied() }
            }
        default: onDenied()
        }
    }

    static func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

private extension String {
    static var alreadySeated: String {
        LiveKitResources.localizedString("tuilivekit.player.coguest.error.already_seated")
    }
    static var applyTimeout: String { LiveKitResources.localizedString("tuilivekit.player.coguest.error.timeout") }
    static var kickedOff: String { LiveKitResources.localizedString("tuilivekit.voiceroom.comic.kicked_off") }
    static var seatTakenReapply: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.comic.seat_taken_reapply")
    }
    static func inviteRejected(_ args: CVarArg...) -> String {
        LiveKitResources.localizedFormat("tuilivekit.voiceroom.comic.invite_rejected", args)
    }
    static func inviteTimeout(_ args: CVarArg...) -> String {
        LiveKitResources.localizedFormat("tuilivekit.voiceroom.comic.invite_timeout", args)
    }
    static var rejected: String { LiveKitResources.localizedString("tuilivekit.player.coguest.error.rejected") }
}

enum VoiceLoungeErrorText {
    static func coGuest(_ error: ErrorInfo) -> String {
        LiveKitResources.localizedString(keys[error.code] ?? "tuilivekit.player.coguest.error.operation_failed")
    }

    static func coGuestApply(_ error: ErrorInfo) -> String {
        LiveKitResources.localizedString(keys[error.code] ?? "tuilivekit.player.coguest.error.apply_failed")
    }

    private static let keys: [Int: String] = [
        100_004: "tuilivekit.player.coguest.error.room_not_exist",
        100_005: "tuilivekit.player.coguest.error.not_room_member",
        100_200: "tuilivekit.player.coguest.error.seat_locked",
        100_202: "tuilivekit.player.coguest.error.already_requesting",
        100_203: "tuilivekit.player.coguest.error.already_on_seat",
        100_205: "tuilivekit.player.coguest.error.seat_full", 100_210: "tuilivekit.player.coguest.error.seat_occupied",
        100_211: "tuilivekit.player.coguest.error.not_supported",
    ]
}
