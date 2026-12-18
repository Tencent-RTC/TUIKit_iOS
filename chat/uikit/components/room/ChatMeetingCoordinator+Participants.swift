import UIKit
import AtomicXCore
import ImSDK_Plus

internal final class ChatMeetingProfileLookup {
    fileprivate var profileCache: [String: ChatMeetingPerson] = [:]
    fileprivate var profileFetchedAt: [String: Date] = [:]
    fileprivate var profileRequests: [String: UUID] = [:]
    fileprivate var profileRetryAfter: [String: Date] = [:]

    internal init() {}

    internal func reset() {
        profileCache.removeAll()
        profileFetchedAt.removeAll()
        profileRequests.removeAll()
        profileRetryAfter.removeAll()
    }
}

extension ChatMeetingCoordinator {
    internal func handleOutgoingCallFinished(roomID: String, call: RoomCall) {
        guard let current = session, current.joined, current.message.roomID == roomID,
              call.caller.userID == LoginStore.shared.state.value.loginUserInfo?.userID,
              current.outgoingInvitations.removeValue(forKey: call.callee.userID) != nil else { return }
        updateInviteExclusions(current)
    }

    internal func handleUnansweredCall(roomID: String, call: RoomCall) {
        guard let current = session, current.joined, current.message.roomID == roomID,
              call.caller.userID == LoginStore.shared.state.value.loginUserInfo?.userID else { return }
        current.outgoingInvitations.removeValue(forKey: call.callee.userID)
        current.callingParticipants.removeAll { $0.id == call.callee.userID }
        updateInviteExclusions(current)
        guard !current.participantIDs.contains(call.callee.userID) else { return }
        rememberInactive([ChatMeetingPerson(id: call.callee.userID, name: call.callee.userName,
                                           avatar: call.callee.avatarURL)], in: current)
        changes.send(current.message.meetingID)
    }

    internal func displayPeople(_ people: [ChatMeetingPerson], for message: ChatMeetingMessage) -> [ChatMeetingPerson] {
        if !account.isEmpty {
            let now = Date()
            let missing = Array(Set(people.map(\.id).filter { id in
                !id.isEmpty && profileLookup.profileRequests[id] == nil
                    && (profileLookup.profileRetryAfter[id].map { $0 <= now } ?? true)
                    && (profileLookup.profileFetchedAt[id].map { now.timeIntervalSince($0) >= Self.profileCacheLifetime } ?? true)
            })).sorted()
            for offset in stride(from: 0, to: missing.count, by: 100) {
                let ids = Array(missing[offset..<min(offset + 100, missing.count)])
                let request = UUID()
                let generation = accountGeneration
                for id in ids { profileLookup.profileRequests[id] = request }
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.roomQueryTimeout) { [weak self] in
                    self?.completeProfiles(nil, ids: ids, request: request, generation: generation, message: message)
                }
                V2TIMManager.sharedInstance().getUsersInfo(ids, succ: { [weak self] profiles in
                    DispatchQueue.main.async {
                        self?.completeProfiles(profiles, ids: ids, request: request, generation: generation, message: message)
                    }
                }, fail: { [weak self] _, _ in
                    DispatchQueue.main.async {
                        self?.completeProfiles(nil, ids: ids, request: request, generation: generation, message: message)
                    }
                })
            }
        }
        return people.map { person in
            let profile = profileLookup.profileCache[person.id]
            return ChatMeetingPerson(id: person.id,
                name: profile.flatMap { $0.name.isEmpty ? nil : $0.name } ?? person.name,
                avatar: profile.flatMap { $0.avatar.isEmpty ? nil : $0.avatar } ?? person.avatar)
        }
    }

    private func completeProfiles(_ profiles: [V2TIMUserFullInfo]?, ids: [String], request: UUID,
                                  generation: UUID, message: ChatMeetingMessage) {
        guard generation == accountGeneration else { return }
        let now = Date()
        var users: [String: V2TIMUserFullInfo] = [:]
        for profile in profiles ?? [] {
            if let id = profile.userID { users[id] = profile }
        }
        var updated = Set<String>()
        for id in ids where profileLookup.profileRequests[id] == request {
            profileLookup.profileRequests.removeValue(forKey: id)
            if let profile = users[id] {
                let person = ChatMeetingPerson(id: id, name: profile.nickName ?? "", avatar: profile.faceURL ?? "")
                if profileLookup.profileCache[id] != person { updated.insert(id) }
                profileLookup.profileCache[id] = person
                profileLookup.profileFetchedAt[id] = now
                profileLookup.profileRetryAfter.removeValue(forKey: id)
            } else {
                profileLookup.profileRetryAfter[id] = now.addingTimeInterval(Self.profileRetryDelay)
            }
        }
        guard !updated.isEmpty else { return }
        var meetings = Set([message.meetingID])
        for known in knownMeetings.values where updated.contains(known.creatorID)
            || snapshots[known.meetingID]?.participants.contains(where: { updated.contains($0.id) }) == true {
            meetings.insert(known.meetingID)
        }
        if let current = session,
           (current.callingParticipants + current.inactiveParticipants).contains(where: { updated.contains($0.id) }) {
            meetings.insert(current.message.meetingID)
        }
        for id in meetings { changes.send(id) }
    }

    private func inviteExclusions(_ current: Session) -> Set<String> {
        var ids = current.participantIDs
        ids.formUnion(current.callingParticipants.map(\.id))
        ids.formUnion(current.outgoingInvitations.keys)
        if let ownID = LoginStore.shared.state.value.loginUserInfo?.userID { ids.insert(ownID) }
        return ids
    }

    internal func updateInviteExclusions(_ current: Session) {
        current.inviteController?.updateExcluded(inviteExclusions(current))
    }

    private func invitationTargets(_ ids: [String], in current: Session) -> Set<String> {
        Set(ids.filter { !$0.isEmpty }).subtracting(inviteExclusions(current))
    }

    private func reserveInvitations(_ ids: Set<String>, in current: Session) -> UUID {
        let request = UUID()
        for id in ids { current.outgoingInvitations[id] = request }
        updateInviteExclusions(current)
        DispatchQueue.main.asyncAfter(deadline: .now() + TimeInterval(Self.invitationTimeout)) { [weak self, weak current] in
            guard let self, let current, self.session === current else { return }
            self.releaseInvitations(ids, request: request, in: current)
        }
        return request
    }

    private func releaseInvitations(_ ids: Set<String>, request: UUID, in current: Session) {
        for id in ids where current.outgoingInvitations[id] == request {
            current.outgoingInvitations.removeValue(forKey: id)
        }
        updateInviteExclusions(current)
    }

    internal func callingPeople(for message: ChatMeetingMessage) -> [ChatMeetingPerson] {
        guard let current = session, current.joined, current.message.meetingID == message.meetingID,
              !ended.contains(message.meetingID) else { return [] }
        return current.callingParticipants.filter { !current.participantIDs.contains($0.id) }
    }

    internal func inactivePeople(for message: ChatMeetingMessage) -> [ChatMeetingPerson] {
        guard let current = session, current.joined, current.message.meetingID == message.meetingID,
              !ended.contains(message.meetingID) else { return [] }
        let callingIDs = Set(current.callingParticipants.map(\.id))
        return current.inactiveParticipants.filter { !current.participantIDs.contains($0.id) && !callingIDs.contains($0.id) }
    }

    internal func rememberInactive(_ people: [ChatMeetingPerson], in current: Session) {
        current.inactiveParticipants = ChatMeetingPerson.ordered(current.inactiveParticipants + people,
                                                                   preserving: current.inactiveParticipants)
    }

    internal func callDirectPeer(in current: Session) {
        let message = current.message
        guard session === current, current.createsRoom, current.joined, current.announced,
              let peerID = message.directPeerID, !inviteExclusions(current).contains(peerID),
              LoginStore.shared.state.value.loginUserInfo?.userID == message.creatorID,
              RoomStore.shared.state.value.currentRoom?.roomID == message.roomID,
              let payload = message.encoded else { return }
        let targets: Set<String> = [peerID]
        let request = reserveInvitations(targets, in: current)
        let generation = accountGeneration
        RoomStore.shared.callUserToRoom(roomID: message.roomID, userIDList: [peerID],
                                       timeout: Self.invitationTimeout, extensionInfo: payload) { [weak self, weak current] result in
            DispatchQueue.main.async {
                guard let self, let current, self.accountGeneration == generation, self.session === current else { return }
                let outcome: RoomCallResult?
                if case .success(let outcomes) = result { outcome = outcomes[peerID] } else { outcome = nil }
                if outcome == .success { return }
                self.releaseInvitations(targets, request: request, in: current)
                if outcome != .alreadyInCalling && outcome != .alreadyInRoom {
                    WindowToastManager.shared.error(meetingText("InvitationFailed"), duration: 1.5)
                }
            }
        }
    }

    internal func invite(_ message: ChatMeetingMessage, from controller: UIViewController) {
        guard let current = session, current.message.roomID == message.roomID,
              snapshot(for: message).joined, message.isCompatible(with: knownMeetings[message.roomID]),
              RoomStore.shared.state.value.currentRoom?.roomID == message.roomID,
              let navigation = controller.navigationController,
              navigation.topViewController === controller,
              navigation.transitionCoordinator == nil,
              controller.presentedViewController == nil, current.inviteController == nil else {
            return
        }
        let picker = ChatMeetingInviteController(
            groupID: ChatUtil.getGroupID(current.message.conversationID),
            excluded: inviteExclusions(current)
        )
        current.inviteController = picker
        picker.onConfirm = { [weak self, weak picker, weak current] ids in
            guard let self, let current else {
                picker?.invalidate()
                return
            }
            self.sendSelectedInvitations(ids, for: message, in: current, picker: picker)
        }
        picker.hidesBottomBarWhenPushed = true
        (controller as? ChatPage)?.dismissInputPanels()
        navigation.pushViewController(picker, animated: true)
        loadParticipants(current) { _ in }
    }

    private func sendSelectedInvitations(_ ids: [String], for message: ChatMeetingMessage, in current: Session,
                                         picker: ChatMeetingInviteController?) {
        guard session === current, snapshot(for: message).joined else {
            picker?.invalidate()
            return
        }
        let generation = accountGeneration
        loadParticipants(current) { [weak self, weak picker] success in
            guard let self, self.accountGeneration == generation, self.session === current,
                  RoomStore.shared.state.value.currentRoom?.roomID == message.roomID else {
                picker?.invalidate()
                return
            }
            let targets = self.invitationTargets(ids, in: current)
            guard !targets.isEmpty else {
                picker?.finishSending(failedIDs: [])
                return
            }
            guard success, let payload = current.message.inRoomInvitationPayload else {
                picker?.finishSending(failedIDs: targets)
                return
            }
            let request = self.reserveInvitations(targets, in: current)
            RoomStore.shared.callUserToRoom(roomID: message.roomID, userIDList: targets.sorted(),
                                           timeout: Self.invitationTimeout, extensionInfo: payload) { [weak self, weak picker] result in
                DispatchQueue.main.async {
                    guard let self, self.accountGeneration == generation, self.session === current else {
                        picker?.invalidate()
                        return
                    }
                    let failed: Set<String>
                    switch result {
                    case .success(let outcomes):
                        failed = targets.filter { outcomes[$0] == nil }
                    case .failure:
                        failed = targets
                    }
                    self.releaseInvitations(failed, request: request, in: current)
                    picker?.finishSending(failedIDs: self.invitationTargets(Array(failed), in: current))
                }
            }
        }
    }

    private func loadParticipants(
        _ current: Session,
        cursor: String? = nil,
        visited: Set<String> = [],
        collected: Set<String> = [],
        completion: @escaping (Bool) -> Void
    ) {
        guard session === current, current.joined else {
            completion(false)
            return
        }
        RoomParticipantStore.create(roomID: current.message.roomID)
            .getParticipantList(cursor: cursor) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self, self.session === current else {
                        completion(false)
                        return
                    }
                    guard case .success(let page) = result else {
                        completion(false)
                        return
                    }
                    let joinedIDs = page.0.filter { $0.roomStatus == .inRoom }.map(\.userID)
                    self.recordAttendance(joinedIDs, for: current.message)
                    let ids = collected.union(joinedIDs)
                    let next = page.1
                    if next.isEmpty {
                        current.participantIDs = ids
                        for id in ids { current.outgoingInvitations.removeValue(forKey: id) }
                        self.updateInviteExclusions(current)
                        completion(true)
                    } else if visited.contains(next) || visited.count >= 100 {
                        completion(false)
                    } else {
                        self.loadParticipants(
                            current,
                            cursor: next,
                            visited: visited.union([next]),
                            collected: ids,
                            completion: completion
                        )
                    }
                }
            }
    }
}
