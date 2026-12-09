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
    var cancelApplicationPrompts: AnyPublisher<Void, Never> { cancelApplicationSubject.eraseToAnyPublisher() }
    var leavePrompts: AnyPublisher<Void, Never> { leaveSubject.eraseToAnyPublisher() }

    private let changeSubject = PassthroughSubject<Void, Never>()
    private let cancelApplicationSubject = PassthroughSubject<Void, Never>()
    private let leaveSubject = PassthroughSubject<Void, Never>()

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

    func promptCancelApplication() { cancelApplicationSubject.send() }

    func promptLeave() { leaveSubject.send() }

    var hasNoFreeGuestSeat: Bool { !seats.contains { $0.role != .host && $0.state == .empty } }

    var isSelfMicOff: Bool {
        guard DeviceStore.shared.state.value.microphoneStatus == .on else { return true }
        return selfSeatUser?.isMicOff ?? true
    }

    @discardableResult func toggleSelfMicrophone() -> Bool {
        guard let user = selfSeatUser else { return true }
        if user.microphoneStatus == .on {
            seatStore?.muteMicrophone()
            return true
        }
        guard user.allowOpenMicrophone else { return false }
        unmuteSelfMicrophone()
        return true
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

    var selfSeatUser: SeatUserInfo? {
        let selfID = selfUserID
        guard !selfID.isEmpty else { return nil }
        return seatStore?.state.value.seatList.first { $0.userInfo.userID == selfID }?.userInfo
    }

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
