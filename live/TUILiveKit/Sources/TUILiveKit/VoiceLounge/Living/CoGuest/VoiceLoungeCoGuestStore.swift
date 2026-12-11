import AVFoundation
import AtomicXCore
import Combine
import Foundation
import UIKit

@MainActor final class VoiceLoungeCoGuestStore {
    enum GuestStatus: Equatable {
        case idle
        case applying
        case onSeat
    }

    enum InvitationEvent {
        case received(LiveUserInfo)
        case cancelled
    }

    var onToast: ((String) -> Void)?

    var invitationEvents: AnyPublisher<InvitationEvent, Never> { invitationSubject.eraseToAnyPublisher() }
    private let invitationSubject = PassthroughSubject<InvitationEvent, Never>()

    var changes: AnyPublisher<Void, Never> { changeSubject.eraseToAnyPublisher() }
    private let changeSubject = PassthroughSubject<Void, Never>()

    private(set) var guestStatus: GuestStatus = .idle {
        didSet {
            guard guestStatus != oldValue else { return }
            changeSubject.send()
        }
    }
    private(set) var pendingUserIDs: Set<String> = []
    private var invitedSeats: [String: Int] = [:]
    private var attemptedAutoCancellations: Set<String> = []
    private var cancelledInviteesAwaitingState: Set<String> = []
    private var sessionID = UUID()

    private var store: CoGuestStore?
    private var seatStore: LiveSeatStore?
    private var barrageStore: BarrageStore?
    static let micOpenBusinessID = "vl_mic_open"
    private static let autoSeatIndex = -1
    private static let seatOccupiedErrorCode = 100_210
    private static let seatLockedErrorCode = 100_200

    var onMicOpenRequested: (() -> Void)?
    var onMicrophoneDenied: (() -> Void)?
    private var liveID = ""
    private var role: VoiceLoungeRole = .audience
    private var cancellables = Set<AnyCancellable>()
    private let applyTimeout: TimeInterval = 60
    private let inviteTimeout: TimeInterval = 30
    private var pendingInviter: LiveUserInfo?
    private(set) var appliedSeatIndex = VoiceLoungeCoGuestStore.autoSeatIndex

    private var selfUserID: String { LoginStore.shared.state.value.loginUserInfo?.userID ?? "" }

    var hasPendingInvitation: Bool { role == .audience && guestStatus != .onSeat && pendingInviter != nil }

    func isSeatInviting(_ seatIndex: Int) -> Bool {
        store?.state.value.invitees.contains { invitedSeats[$0.userID] == seatIndex } ?? false
    }

    func activate(liveID: String, role: VoiceLoungeRole) {
        guard !liveID.isEmpty else { return }
        if self.liveID == liveID, store != nil { return }
        deactivate()
        self.liveID = liveID
        self.role = role
        let store = CoGuestStore.create(liveID: liveID)
        self.store = store
        let barrageStore = BarrageStore.create(liveID: liveID)
        self.barrageStore = barrageStore

        store.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] state in self?.apply(state) }.store(
            in: &cancellables)

        switch role {
        case .audience:
            store.guestEventPublisher.receive(on: DispatchQueue.main).sink { [weak self] event in
                self?.handleGuestEvent(event)
            }.store(in: &cancellables)
        case .host:
            let seatStore = LiveSeatStore.create(liveID: liveID)
            self.seatStore = seatStore
            seatStore.state.subscribe().map { Self.occupiedSeats($0.seatList) }.removeDuplicates().receive(
                on: DispatchQueue.main
            ).sink { [weak self] _ in
                guard let self else { return }
                self.cancelInvitationsForOccupiedSeats()
            }.store(in: &cancellables)
            store.hostEventPublisher.receive(on: DispatchQueue.main).sink { [weak self] event in
                self?.handleHostEvent(event)
            }.store(in: &cancellables)
        }
        barrageStore.CustomMessageEventPublisher.receive(on: DispatchQueue.main).sink { [weak self] event in
            self?.handleCustomMessage(event)
        }.store(in: &cancellables)
    }

    func deactivate() {
        if role == .audience {
            switch guestStatus {
            case .applying: store?.cancelApplication(completion: nil)
            case .onSeat: store?.disConnect(completion: nil)
            case .idle: break
            }
            if let inviterID = pendingInviter?.userID { store?.rejectInvitation(inviterID: inviterID, completion: nil) }
        }
        if role == .audience, guestStatus == .onSeat { DeviceStore.shared.closeLocalMicrophone() }
        sessionID = UUID()
        cancellables.removeAll()
        store = nil
        seatStore = nil
        barrageStore = nil
        liveID = ""
        pendingUserIDs = []
        invitedSeats = [:]
        attemptedAutoCancellations = []
        cancelledInviteesAwaitingState = []
        appliedSeatIndex = Self.autoSeatIndex
        pendingInviter = nil
        guestStatus = .idle
        changeSubject.send()
    }

    @discardableResult func promptPendingInvitation() -> Bool {
        guard hasPendingInvitation, let pendingInviter else { return false }
        invitationSubject.send(.received(pendingInviter))
        return true
    }

    func apply(seatIndex: Int) {
        guard role == .audience, guestStatus == .idle, store != nil else { return }
        if promptPendingInvitation() { return }
        VoiceLoungeMicrophonePermission.request(
            onGranted: { [weak self] in self?.applyForSeat(seatIndex) },
            onDenied: { [weak self] in self?.onMicrophoneDenied?() })
    }

    private func applyForSeat(_ seatIndex: Int) {
        guard role == .audience, guestStatus == .idle, store != nil else { return }
        guestStatus = .applying
        requestSeat(seatIndex)
    }

    private func requestSeat(_ seatIndex: Int) {
        guard let store else { return }
        appliedSeatIndex = seatIndex
        store.applyForSeat(seatIndex: seatIndex, timeout: applyTimeout, extraInfo: "{\"mediaType\":\"audio\"}") {
            [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .success: break
                case .failure(let error):
                    LiveKitLog.error(
                        "[VoiceLoungeCoGuest] applyForSeat failed: code=\(error.code), message=\(error.message)")
                    guard self.guestStatus == .applying else { return }
                    if seatIndex >= 0,
                        error.code == Self.seatOccupiedErrorCode || error.code == Self.seatLockedErrorCode
                    {
                        self.requestSeat(Self.autoSeatIndex)
                    } else {
                        self.guestStatus = .idle
                        self.onToast?(VoiceLoungeErrorText.coGuestApply(error))
                    }
                }
            }
        }
    }

    func switchApplication(to seatIndex: Int) {
        guard role == .audience, guestStatus == .applying, let store else { return }
        store.cancelApplication { [weak self] result in
            Task { @MainActor in
                guard let self, self.guestStatus == .applying else { return }
                if case .failure = result {
                    self.onToast?(.switchFailed)
                    return
                }
                self.requestSeat(seatIndex)
            }
        }
    }

    func cancelApplication() {
        guard role == .audience, guestStatus == .applying, let store else { return }
        store.cancelApplication(completion: nil)
        guestStatus = .idle
    }

    func leaveSeat() {
        guard role == .audience, guestStatus == .onSeat, let store else { return }
        store.disConnect { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .success:
                    self.guestStatus = .idle
                    DeviceStore.shared.closeLocalMicrophone()
                case .failure(let error): self.onToast?(VoiceLoungeErrorText.coGuest(error))
                }
            }
        }
    }

    func acceptInvitation() {
        guard role == .audience, let store, let inviterID = pendingInviter?.userID else { return }
        clearPendingInvitation()
        if guestStatus == .applying {
            store.cancelApplication(completion: nil)
            guestStatus = .idle
        }
        store.acceptInvitation(inviterID: inviterID) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .success: self.openMicrophone()
                case .failure(let error): self.onToast?(VoiceLoungeErrorText.coGuest(error))
                }
            }
        }
    }

    func rejectInvitation() {
        guard role == .audience, let store, let inviterID = pendingInviter?.userID else { return }
        clearPendingInvitation()
        store.rejectInvitation(inviterID: inviterID, completion: nil)
    }

    private func clearPendingInvitation() { pendingInviter = nil }

    func invite(userID: String, seatIndex: Int) {
        guard store?.state.value.invitees.contains(where: { $0.userID == userID }) != true else { return }
        perform(
            userID: userID,
            didFinish: { owner, result in if case .failure = result { owner.removeInvitationTracking(for: userID) } }
        ) { [inviteTimeout] store, completion in
            self.attemptedAutoCancellations.remove(userID)
            self.invitedSeats[userID] = seatIndex
            store.inviteToSeat(
                userID: userID, seatIndex: seatIndex, timeout: inviteTimeout, extraInfo: nil, completion: completion)
        }
    }

    func cancelInvitation(userID: String) { cancelInvitation(userID: userID, automatic: false) }

    private func cancelInvitation(userID: String, automatic: Bool) {
        guard !cancelledInviteesAwaitingState.contains(userID) else { return }
        perform(
            userID: userID, showError: !automatic,
            didFinish: { owner, result in
                switch result {
                case .success:
                    owner.removeInvitationTracking(for: userID)
                    if owner.store?.state.value.invitees.contains(where: { $0.userID == userID }) == true {
                        owner.cancelledInviteesAwaitingState.insert(userID)
                    }
                case .failure(let error) where automatic:
                    LiveKitLog.warn(
                        "[VoiceLoungeCoGuest] auto cancel invitation failed: code=\(error.code), message=\(error.message)"
                    )
                case .failure: break
                }
            }
        ) { store, completion in
            if automatic { self.attemptedAutoCancellations.insert(userID) }
            store.cancelInvitation(inviteeID: userID, completion: completion)
        }
    }

    private func cancelInvitationsForOccupiedSeats() {
        guard let store, let seatStore, !invitedSeats.isEmpty else { return }
        let occupied = Self.occupiedSeats(seatStore.state.value.seatList)
        for invitee in store.state.value.invitees {
            let userID = invitee.userID
            guard !pendingUserIDs.contains(userID), !attemptedAutoCancellations.contains(userID),
                let index = invitedSeats[userID], index >= 0, let occupant = occupied[index], occupant != userID
            else { continue }
            cancelInvitation(userID: userID, automatic: true)
        }
    }

    private nonisolated static func occupiedSeats(_ seats: [SeatInfo]) -> [Int: String] {
        var occupied: [Int: String] = [:]
        for seat in seats where !seat.userInfo.userID.isEmpty { occupied[seat.index] = seat.userInfo.userID }
        return occupied
    }

    private func removeInvitationTracking(for userID: String) {
        invitedSeats.removeValue(forKey: userID)
        attemptedAutoCancellations.remove(userID)
    }

    func accept(userID: String) {
        perform(userID: userID) { [seatOccupiedErrorCode = Self.seatOccupiedErrorCode] store, completion in
            store.acceptApplication(userID: userID) { result in
                if case .failure(let error) = result, error.code == seatOccupiedErrorCode {
                    store.rejectApplication(userID: userID, completion: nil)
                }
                completion(result)
            }
        }
    }

    func reject(userID: String) {
        perform(userID: userID) { store, completion in store.rejectApplication(userID: userID, completion: completion) }
    }

    private func perform(
        userID: String, showError: Bool = true,
        didFinish: ((VoiceLoungeCoGuestStore, Result<Void, ErrorInfo>) -> Void)? = nil,
        action: (CoGuestStore, @escaping CompletionClosure) -> Void
    ) {
        guard role == .host, let store, !userID.isEmpty, pendingUserIDs.insert(userID).inserted else { return }
        let sessionID = self.sessionID
        action(store) { [weak self] result in
            Task { @MainActor in
                guard let self, self.sessionID == sessionID else { return }
                self.pendingUserIDs.remove(userID)
                didFinish?(self, result)
                if showError, case .failure(let error) = result { self.onToast?(VoiceLoungeErrorText.coGuest(error)) }
                self.cancelInvitationsForOccupiedSeats()
                self.notifyApplicants()
            }
        }
        notifyApplicants()
    }

    private func apply(_ state: CoGuestState) {
        switch role {
        case .host:
            if let store, !cancelledInviteesAwaitingState.isEmpty {
                cancelledInviteesAwaitingState.formIntersection(store.state.value.invitees.map(\.userID))
            }
            cancelInvitationsForOccupiedSeats()
            notifyApplicants()
        case .audience:
            let selfID = selfUserID
            guard !selfID.isEmpty else { return }
            let onSeat = state.connected.contains { $0.userID == selfID }
            if onSeat { guestStatus = .onSeat } else if guestStatus == .onSeat { guestStatus = .idle }
        }
    }

    private func notifyApplicants() { changeSubject.send() }

    private func handleGuestEvent(_ event: GuestEvent) {
        switch event {
        case .onGuestApplicationResponded(let isAccept, _):
            if isAccept {
                openMicrophone()
            } else {
                guestStatus = .idle
                let seatIndex = appliedSeatIndex
                let isSeatTaken =
                    seatIndex >= 0
                    && LiveSeatStore.create(liveID: liveID).state.value.seatList.contains {
                        $0.index == seatIndex && !$0.userInfo.userID.isEmpty && $0.userInfo.userID != selfUserID
                    }
                onToast?(isSeatTaken ? .seatTakenReapply : .rejected)
            }
        case .onGuestApplicationNoResponse(let reason):
            onToast?(reason == .alreadySeated ? .alreadySeated : .applyTimeout)
            if guestStatus == .applying { guestStatus = .idle }
        case .onKickedOffSeat:
            DeviceStore.shared.closeLocalMicrophone()
            guestStatus = .idle
            onToast?(.kickedOff)
        case .onHostInvitationReceived(let hostUser):
            guard guestStatus != .onSeat else { return }
            pendingInviter = hostUser
            invitationSubject.send(.received(hostUser))
        case .onHostInvitationCancelled:
            clearPendingInvitation()
            invitationSubject.send(.cancelled)
        @unknown default: break
        }
    }

    private func handleHostEvent(_ event: HostEvent) {
        switch event {
        case .onHostInvitationResponded(let isAccept, let user):
            if !isAccept { onToast?(.inviteRejected(Self.displayName(user))) }
        case .onHostInvitationNoResponse(let user, _): onToast?(.inviteTimeout(Self.displayName(user)))
        default: break
        }
    }

    func requestOpenMicrophone(userID: String) {
        guard role == .host, !userID.isEmpty else { return }
        barrageStore?.sendCustomMessage(
            businessID: Self.micOpenBusinessID, data: "{\"user\":\"\(userID)\"}", completion: nil)
    }

    private func handleCustomMessage(_ event: CustomMessageEvent) {
        guard case .customMessageReceived(let barrage) = event else { return }
        switch (role, barrage.businessID) {
        case (.audience, Self.micOpenBusinessID): handleMicOpenRequest(barrage)
        default: break
        }
    }

    private func handleMicOpenRequest(_ barrage: Barrage) {
        guard guestStatus == .onSeat, let data = barrage.data.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            (json["user"] as? String) == selfUserID
        else { return }
        onMicOpenRequested?()
    }

    private static func displayName(_ user: LiveUserInfo) -> String {
        user.userName.isEmpty ? user.userID : user.userName
    }

    func openMicrophone() {
        VoiceLoungeMicrophonePermission.request(
            onGranted: { DeviceStore.shared.openLocalMicrophone(completion: nil) },
            onDenied: { [weak self] in self?.onMicrophoneDenied?() })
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
    static var switchFailed: String { LiveKitResources.localizedString("tuilivekit.voiceroom.comic.switch_failed") }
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
