import AtomicXCore
import Combine
import Foundation
import UIKit

@MainActor final class VoiceLoungeSeatStore {
    let liveID: String
    let role: VoiceLoungeRole
    let coGuest: VoiceLoungeCoGuestStore
    let settings: VoiceLoungeSettings

    var layout: VoiceLoungeSeatLayout { settings.seatLayout }
    var skin: VoiceLoungeSkin { settings.skin }
    private(set) var seats: [VoiceLoungeSeat] = VoiceLoungeSeatTemplate.seats(
        for: .oneV8, hostName: "", hostAvatarURL: "")
    var isHostMicOff = false { didSet { if oldValue != isHostMicOff { refresh() } } }

    var changes: AnyPublisher<Void, Never> { changeSubject.eraseToAnyPublisher() }
    private let changeSubject = PassthroughSubject<Void, Never>()

    private var speakingUsers: [String: Int] = [:]
    private var localMicVolume = 0
    private var adminUserIDs: Set<String> = []
    private var isStaleCleanupEnabled = false
    private var hasCleanedStaleSeats = false
    private var hasCleanedStaleAdmins = false

    private var seatStore: LiveSeatStore?
    private var audienceStore: LiveAudienceStore?
    private var sessionCancellables = Set<AnyCancellable>()
    private var audienceCancellables = Set<AnyCancellable>()
    private var bindingCancellables = Set<AnyCancellable>()

    init(liveID: String, role: VoiceLoungeRole, coGuest: VoiceLoungeCoGuestStore, settings: VoiceLoungeSettings) {
        self.liveID = liveID
        self.role = role
        self.coGuest = coGuest
        self.settings = settings
        settings.changes.sink { [weak self] in self?.refresh(force: true) }.store(in: &bindingCancellables)
    }

}

extension VoiceLoungeSeatStore {
    func activate() {
        guard seatStore == nil else { return }
        let store = LiveSeatStore.create(liveID: liveID)
        seatStore = store
        store.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] state in
            self?.applySeatState(speakingUsers: state.speakingUsers)
        }.store(in: &sessionCancellables)
        DeviceStore.shared.state.subscribe().map { state -> (Bool, Int) in
            let isOn = state.microphoneStatus == .on
            return (isOn, isOn ? state.currentMicVolume : 0)
        }.removeDuplicates { previous, current in previous.0 == current.0 && previous.1 == current.1 }.receive(
            on: DispatchQueue.main
        ).sink { [weak self] device in
            self?.localMicVolume = device.1
            self?.refresh()
        }.store(in: &sessionCancellables)
    }

    func activateAudienceList() {
        guard audienceStore == nil else { return }
        let store = LiveAudienceStore.create(liveID: liveID)
        audienceStore = store
        store.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self else { return }
            self.adminUserIDs = Set(state.adminList.map(\.userID).filter { !$0.isEmpty })
            self.cleanStaleAdminsIfNeeded()
            self.refresh()
        }.store(in: &audienceCancellables)
        store.fetchAudienceList(completion: nil)
    }

    func enableStaleCleanup() {
        guard role == .host else { return }
        isStaleCleanupEnabled = true
        cleanStaleSeatsIfNeeded()
        cleanStaleAdminsIfNeeded()
    }

    func deactivate() {
        sessionCancellables.removeAll()
        audienceCancellables.removeAll()
        seatStore = nil
        audienceStore = nil
        speakingUsers = [:]
        localMicVolume = 0
        adminUserIDs = []
        isStaleCleanupEnabled = false
        hasCleanedStaleSeats = false
        hasCleanedStaleAdmins = false
        isHostMicOff = false
        refresh()
    }

    func moveCandidates(targetIndex: Int) -> [SeatInfo] {
        guard role == .host, let seatStore, !selfUserID.isEmpty else { return [] }
        let guestIndices = Set(seats.lazy.filter { $0.role == .guest }.map(\.index))
        return seatMoveCandidates(
            seatStore.state.value.seatList, targetIndex: targetIndex, guestIndices: guestIndices, hostID: selfUserID)
    }

    func moveUserToSeat(userID: String, sourceIndex: Int, targetIndex: Int, completion: @escaping CompletionClosure)
        -> Bool
    {
        guard let seatStore,
            moveCandidates(targetIndex: targetIndex).contains(where: {
                $0.index == sourceIndex && $0.userInfo.userID == userID
            })
        else { return false }
        seatStore.moveUserToSeat(
            userID: userID, targetIndex: targetIndex, policy: .abortWhenOccupied, completion: completion)
        return true
    }

    var hasNoFreeGuestSeat: Bool { !seats.contains { $0.role != .host && $0.state == .empty } }

    var selfSeat: SeatInfo? {
        let selfID = selfUserID
        guard !selfID.isEmpty else { return nil }
        return seatStore?.state.value.seatList.first { $0.userInfo.userID == selfID }
    }

    func validateApplicationTarget(_ seatIndex: Int) -> Bool {
        guard let seatStore else { return false }
        let sdkSeats = seatStore.state.value.seatList
        let guestIndices = Set(seats.lazy.filter { $0.role != .host }.map(\.index))
        let sdkGuestSeats = sdkSeats.filter { guestIndices.contains($0.index) }
        if seatIndex == -1 {
            guard sdkGuestSeats.contains(where: { !$0.isLocked && $0.userInfo.userID.isEmpty }) else {
                LiveToast.show(LiveKitResources.localizedString("tuilivekit.player.coguest.error.seat_full"))
                return false
            }
        } else {
            guard let seat = sdkGuestSeats.first(where: { $0.index == seatIndex }), seat.userInfo.userID.isEmpty else {
                LiveToast.show(LiveKitResources.localizedString("tuilivekit.voiceroom.comic.seat_taken_reapply"))
                return false
            }
            guard !seat.isLocked else {
                LiveToast.show(LiveKitResources.localizedString("tuilivekit.player.coguest.error.seat_locked"))
                return false
            }
        }
        return true
    }

    var isSelfMicOff: Bool {
        guard DeviceStore.shared.state.value.microphoneStatus == .on else { return true }
        return selfSeatUser?.isMicOff ?? true
    }

    func setSelfMicrophoneMuted(_ muted: Bool) {
        guard coGuest.isOnSeat, let user = selfSeatUser, muted != isSelfMicOff else { return }
        if muted {
            seatStore?.muteMicrophone()
        } else if user.allowOpenMicrophone {
            unmuteSelfMicrophone()
        } else {
            LiveToast.show(LiveKitResources.localizedString("tuilivekit.voiceroom.seat.muted_by_host"))
        }
    }

    func unmuteSelfMicrophone() {
        guard let seatStore else { return }
        seatStore.unmuteMicrophone { result in
            guard case .failure(let error) = result else { return }
            LiveKitLog.error("[VoiceLounge] unmute self failed: code=\(error.code), message=\(error.message)")
        }
        if DeviceStore.shared.state.value.microphoneStatus != .on { coGuest.openMicrophone() }
    }
}

private extension VoiceLoungeSeatStore {
    static let speakingVolumeThreshold = 5

    var selfUserID: String { LoginStore.shared.state.value.loginUserInfo?.userID ?? "" }

    var selfSeatUser: SeatUserInfo? { selfSeat?.userInfo }

    func applySeatState(speakingUsers: [String: Int]) {
        self.speakingUsers = speakingUsers
        if role == .host { cleanStaleSeatsIfNeeded() }
        refresh()
    }

    func cleanStaleSeatsIfNeeded() {
        guard role == .host, isStaleCleanupEnabled, !hasCleanedStaleSeats, let seatStore else { return }
        hasCleanedStaleSeats = true
        let selfID = selfUserID
        let stale = seatStore.state.value.seatList.map(\.userInfo.userID).filter { !$0.isEmpty && $0 != selfID }
        guard !stale.isEmpty else { return }
        LiveKitLog.info("[VoiceLounge] clean stale seats on start: \(stale)")
        stale.forEach { seatStore.kickUserOutOfSeat(userID: $0, completion: nil) }
    }

    func cleanStaleAdminsIfNeeded() {
        guard role == .host, isStaleCleanupEnabled, !hasCleanedStaleAdmins, let audienceStore else { return }
        hasCleanedStaleAdmins = true
        let selfID = selfUserID
        let stale = adminUserIDs.filter { $0 != selfID }
        guard !stale.isEmpty else { return }
        LiveKitLog.info("[VoiceLounge] clean stale admins on start: \(stale)")
        stale.forEach { audienceStore.revokeAdministrator(userID: $0, completion: nil) }
    }

    func refresh(force: Bool = false) {
        var next = overlaySeats(
            VoiceLoungeSeatTemplate.seats(
                for: layout, hostName: settings.hostName, hostAvatarURL: settings.hostAvatarURL),
            with: seatStore?.state.value.seatList ?? [])
        if role == .host, let index = next.firstIndex(where: { $0.role == .host }) {
            next[index].isMuted = isHostMicOff
        }
        for index in next.indices { next[index].accentColor = skin.mid }
        guard force || next != seats else { return }
        seats = next
        changeSubject.send()
    }

    func overlaySeats(_ base: [VoiceLoungeSeat], with seatList: [SeatInfo]) -> [VoiceLoungeSeat] {
        base.map { seat in
            var result = seat
            if let sdk = seatList.first(where: { $0.index == seat.index }) {
                if !sdk.userInfo.userID.isEmpty {
                    result.state = .occupied
                    result.userID = sdk.userInfo.userID
                    let name = result.userID == settings.hostUserID ? settings.hostName : ""
                    result.name =
                        name.isEmpty
                        ? (sdk.userInfo.userName.isEmpty ? sdk.userInfo.userID : sdk.userInfo.userName) : name
                    result.avatarURL = sdk.userInfo.avatarURL
                    result.isMuted = sdk.userInfo.userID == selfUserID ? isSelfMicOff : sdk.userInfo.isMicOff
                    result.isAdmin = isAdministrator(sdk.userInfo)
                } else if sdk.isLocked {
                    result.state = .locked
                }
            }
            if result.role == .host, result.userID.isEmpty { result.userID = settings.hostUserID }
            result.isSpeaking = result.state == .occupied && isSpeaking(result.userID)
            return result
        }
    }

    func isAdministrator(_ info: SeatUserInfo) -> Bool { adminUserIDs.contains(info.userID) || info.role == .admin }

    func isSpeaking(_ userID: String) -> Bool {
        guard !userID.isEmpty else { return false }
        let volume = userID == selfUserID ? localMicVolume : (speakingUsers[userID] ?? 0)
        return volume > Self.speakingVolumeThreshold
    }

}

private func seatMoveCandidates(_ seats: [SeatInfo], targetIndex: Int, guestIndices: Set<Int>, hostID: String)
    -> [SeatInfo]
{
    guard guestIndices.contains(targetIndex), let target = seats.first(where: { $0.index == targetIndex }),
        !target.isLocked, target.userInfo.userID.isEmpty
    else { return [] }
    return seats.filter {
        guestIndices.contains($0.index) && !$0.userInfo.userID.isEmpty && $0.userInfo.userID != hostID
    }.sorted { $0.index < $1.index }
}

struct VoiceLoungeSeat: Equatable {
    enum Role: Equatable {
        case host
        case featuredHost
        case guest
    }

    enum State: Equatable {
        case empty
        case occupied
        case locked
    }

    let index: Int
    var role: Role
    var state: State
    var name: String
    var avatarURL: String
    var userID: String = ""
    var isSpeaking: Bool
    var isMuted: Bool
    var isAdmin: Bool = false
    var accentColor: UIColor?

    init(
        index: Int, role: Role = .guest, state: State = .empty, name: String = "", avatarURL: String = "",
        isSpeaking: Bool = false, isMuted: Bool = false
    ) {
        self.index = index
        self.role = role
        self.state = state
        self.name = name
        self.avatarURL = avatarURL
        self.isSpeaking = isSpeaking
        self.isMuted = isMuted
    }
}

enum VoiceLoungeSeatTemplate {
    static func seats(for layout: VoiceLoungeSeatLayout, hostName: String, hostAvatarURL: String) -> [VoiceLoungeSeat] {
        let hostState: VoiceLoungeSeat.State = hostName.isEmpty ? .empty : .occupied
        switch layout {
        case .oneV8, .oneV8x:
            var seats: [VoiceLoungeSeat] = [
                VoiceLoungeSeat(index: 0, role: .host, state: hostState, name: hostName, avatarURL: hostAvatarURL)
            ]
            for i in 1...8 { seats.append(VoiceLoungeSeat(index: i, role: .guest, state: .empty)) }
            return seats
        case .twoV8:
            var seats: [VoiceLoungeSeat] = [
                VoiceLoungeSeat(index: 0, role: .host, state: hostState, name: hostName, avatarURL: hostAvatarURL),
                VoiceLoungeSeat(index: 1, role: .featuredHost, state: .empty),
            ]
            for i in 2...9 { seats.append(VoiceLoungeSeat(index: i, role: .guest, state: .empty)) }
            return seats
        case .duo:
            return [
                VoiceLoungeSeat(index: 0, role: .host, state: hostState, name: hostName, avatarURL: hostAvatarURL),
                VoiceLoungeSeat(index: 1, role: .guest, state: .empty),
            ]
        }
    }

    static func oneV8(hostName: String, hostAvatarURL: String) -> [VoiceLoungeSeat] {
        seats(for: .oneV8, hostName: hostName, hostAvatarURL: hostAvatarURL)
    }
}

extension SeatUserInfo { var isMicOff: Bool { microphoneStatus != .on || !allowOpenMicrophone } }
