import UIKit
import Combine
import AtomicXCore
import ImSDK_Plus

extension ChatMeetingCoordinator {
    private static let chatInvokeRoom = 1021

    internal func start(conversationID: String, from controller: UIViewController) {
        guard canEnter(), let profile = LoginStore.shared.state.value.loginUserInfo else { return }
        let name = profile.nickname.flatMap { $0.isEmpty ? nil : $0 } ?? profile.userID
        let message = ChatMeetingMessage.create(conversationID: conversationID, userID: profile.userID, name: name)
        if let peerID = message.directPeerID {
            guard peerID != profile.userID else { return }
            open(message, createsRoom: true, from: controller)
            return
        }
        guard let groupID = ChatUtil.getGroupID(conversationID), !groupID.isEmpty else { return }
        let request = UUID()
        operationID = request
        let generation = accountGeneration
        V2TIMManager.sharedInstance().getGroupAttributes(
            groupID,
            keys: ["inner_attr_kit_info"],
            succ: { [weak self, weak controller] attributes in
                DispatchQueue.main.async {
                    guard let self, self.accountGeneration == generation, self.operationID == request else {
                        return
                    }
                    self.operationID = nil
                    if let raw = attributes?["inner_attr_kit_info"] as? String,
                       let data = raw.data(using: .utf8),
                       let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       state["business_type"] as? String == "callkit",
                       !(state["call_id"] as? String ?? "").isEmpty {
                        WindowToastManager.shared.error(meetingText("Busy"), duration: 1.5)
                        return
                    }
                    guard let controller, self.canEnter() else {
                        return
                    }
                    self.open(message.refreshedInvitation, createsRoom: true, from: controller)
                }
            },
            fail: { [weak self] _, _ in
                DispatchQueue.main.async {
                    guard let self, self.accountGeneration == generation, self.operationID == request else {
                        return
                    }
                    self.operationID = nil
                    WindowToastManager.shared.error(meetingText("QueryFailed"), duration: 1.5)
                }
            }
        )
    }

    internal func open(_ message: ChatMeetingMessage, createsRoom: Bool, from controller: UIViewController) {
        guard let source = controller.view.window, source.windowScene != nil else { return }
        open(message, createsRoom: createsRoom, source: source)
    }

    internal func open(_ message: ChatMeetingMessage, createsRoom: Bool, source: UIWindow, attachesToJoinedRoom: Bool = false) {
        let current = Session(message: message, createsRoom: createsRoom, attachesToJoinedRoom: attachesToJoinedRoom)
        current.sourceWindow = source
        session = current
        if knownMeetings[message.roomID] == nil || !message.conversationID.isEmpty {
            knownMeetings[message.roomID] = message
        }
        var snapshot = snapshots[message.meetingID] ?? ChatMeetingSnapshot()
        snapshot.status = createsRoom ? .starting : .running
        snapshot.busy = true
        snapshots[message.meetingID] = snapshot
        changes.send(message.meetingID)
        if createsRoom {
            V2TIMManager.sharedInstance().callExperimentalAPI(
                api: "reportTUIFeatureUsage",
                param: #"{"UIComponentType":\#(Self.chatInvokeRoom)}"# as NSString,
                succ: { _ in },
                fail: { _, _ in }
            )
            publishMeetingInvitation(current)
        } else {
            connectMeetingPage(current)
        }
    }

    private func connectMeetingPage(_ current: Session) {
        guard session === current, current.navigation == nil,
              current.sourceWindow?.windowScene != nil else {
            return
        }
        let message = current.message
        let behavior: ChatRoomBehavior = current.createsRoom ? .createAndJoin
            : current.attachesToJoinedRoom ? .attachToJoinedRoom : .join
        let container = ChatMeetingContainer(roomID: message.roomID, title: message.title, behavior: behavior)
        let navigation = ChatMeetingNavigationController(meeting: container)
        navigation.onMeetingClosed = { [weak self, weak current] in
            guard let self, let current, self.session === current else { return }
            self.handleMeetingPageClosed(current)
        }
        container.canMinimize = { [weak self, weak current] in
            guard let self, let current else {
                return false
            }
            return self.session === current && current.joined
        }
        container.onMinimize = { [weak self] in self?.minimize() }
        container.onMeetingViewUnavailable = { [weak self, weak current] in
            guard let self, let current, self.session === current else { return }
            self.failToOpenMeetingPage(current)
        }
        current.navigation = navigation
        let participantStore = RoomParticipantStore.create(roomID: message.roomID)
        observeActiveParticipants(current, store: participantStore)
        observePendingParticipants(current, store: participantStore)
        observeParticipantEvents(current, store: participantStore)
        observeLocalMembership(current, store: participantStore)
        scheduleGroupHeartbeat(current)
        if current.createsRoom {
            navigation.prepareMeetingPage()
            navigation.topViewController?.loadViewIfNeeded()
        } else if !showMeetingPage(current) {
            failToOpenMeetingPage(current)
            return
        }
        synchronizeMembership(current)
    }

    private func failToOpenMeetingPage(_ current: Session) {
        let message = current.message
        if current.createsRoom, !current.joined {
            handleMeetingPageClosed(current)
            return
        }
        if current.joined {
            finishSession(current, ended: false)
        } else {
            closeSessionPresentation(current, animated: false)
            session = nil
            markQueryUnavailable(message)
        }
        if RoomStore.shared.state.value.currentRoom?.roomID == message.roomID {
            RoomStore.shared.leaveRoom(completion: nil)
        }
        WindowToastManager.shared.error(meetingText("QueryFailed"), duration: 1.5)
    }

    private func handleMeetingPageClosed(_ current: Session) {
        let message = current.message
        if RoomStore.shared.state.value.currentRoom?.roomID == message.roomID {
            current.navigation?.restoreMeeting()
            minimize()
            WindowToastManager.shared.error(meetingText("StillInMeeting"), duration: 1.5)
        } else if current.createsRoom, !current.joined {
            markEnded(message)
            if current.announced {
                notifyEnd(message)
            }
            finishSession(current, ended: true)
            WindowToastManager.shared.error(meetingText("StartFailed"), duration: 1.5)
        } else {
            finishSession(current, ended: false)
        }
    }

    private func observeActiveParticipants(_ current: Session, store participantStore: RoomParticipantStore) {
        let message = current.message
        participantStore.state
            .subscribe(StatePublisherSelector(keyPath: \.participantList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak current] participants in
                guard let self, let current, self.session === current else {
                    return
                }
                let inRoom = participants.filter { $0.roomStatus == .inRoom }
                current.participantIDs = Set(inRoom.map(\.userID))
                current.observedInRoomIDs.formUnion(current.participantIDs)
                current.inactiveParticipants.removeAll { current.participantIDs.contains($0.id) }
                for id in current.participantIDs { current.outgoingInvitations.removeValue(forKey: id) }
                self.updateInviteExclusions(current)
                var snapshot = self.snapshot(for: message)
                let incoming = inRoom.map {
                    ChatMeetingPerson(id: $0.userID, name: $0.userName, avatar: $0.avatarURL)
                }
                snapshot.participants = ChatMeetingPerson.ordered(incoming, preserving: snapshot.participants)
                self.recordAttendance(incoming.map(\.id), for: message)
                if current.joined, !inRoom.isEmpty {
                    let roomCount = RoomStore.shared.state.value.currentRoom?.participantCount ?? 0
                    snapshot.participantCount = max(roomCount, inRoom.count)
                    current.lastParticipantCount = snapshot.participantCount
                }
                self.snapshots[message.meetingID] = snapshot
                self.changes.send(message.meetingID)
                if current.joined { self.queueGroupState(message) }
            }.store(in: &current.subscriptions)
    }

    private func observePendingParticipants(_ current: Session, store participantStore: RoomParticipantStore) {
        let message = current.message
        participantStore.state
            .subscribe(StatePublisherSelector(keyPath: \.pendingParticipantList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak current] participants in
                guard let self, let current, self.session === current else { return }
                let calling = participants.filter { $0.roomStatus == .inCalling }.map {
                    ChatMeetingPerson(id: $0.userID, name: $0.userName, avatar: $0.avatarURL)
                }
                let ordered = ChatMeetingPerson.ordered(calling, preserving: current.callingParticipants)
                let previousInactive = current.inactiveParticipants
                let callingIDs = Set(ordered.map(\.id))
                for id in callingIDs { current.outgoingInvitations.removeValue(forKey: id) }
                current.inactiveParticipants.removeAll { callingIDs.contains($0.id) }
                self.rememberInactive(participants.filter { $0.roomStatus == .callRejected || $0.roomStatus == .callTimeout }.map {
                    ChatMeetingPerson(id: $0.userID, name: $0.userName, avatar: $0.avatarURL)
                }, in: current)
                guard current.callingParticipants != ordered || current.inactiveParticipants != previousInactive else { return }
                current.callingParticipants = ordered
                self.updateInviteExclusions(current)
                self.changes.send(message.meetingID)
            }.store(in: &current.subscriptions)
    }

    private func observeParticipantEvents(_ current: Session, store participantStore: RoomParticipantStore) {
        let message = current.message
        participantStore.participantEventPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak current] event in
                guard let self, let current, self.session === current, current.joined else { return }
                switch event {
                case .onParticipantJoined(let person):
                    self.recordAttendance([person.userID], for: message)
                    current.observedInRoomIDs.insert(person.userID)
                    current.inactiveParticipants.removeAll { $0.id == person.userID }
                    current.callingParticipants.removeAll { $0.id == person.userID }
                case .onParticipantLeft(let person):
                    guard current.observedInRoomIDs.remove(person.userID) != nil else { return }
                    self.rememberInactive([ChatMeetingPerson(id: person.userID, name: person.userName, avatar: person.avatarURL)], in: current)
                default:
                    return
                }
                self.changes.send(message.meetingID)
            }.store(in: &current.subscriptions)
    }

    private func observeLocalMembership(_ current: Session, store participantStore: RoomParticipantStore) {
        participantStore.state
            .subscribe(StatePublisherSelector(keyPath: \.localParticipant))
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak current] _ in
                guard let self, let current else {
                    return
                }
                self.synchronizeMembership(current)
            }.store(in: &current.subscriptions)
    }

    private func scheduleGroupHeartbeat(_ current: Session) {
        let message = current.message
        guard ChatUtil.getGroupID(message.conversationID)?.isEmpty == false else { return }
        Timer.publish(every: Self.groupHeartbeatInterval, on: .main, in: .common).autoconnect()
            .sink { [weak self, weak current] _ in
                guard let self, let current, self.session === current, current.joined,
                      !self.ended.contains(message.meetingID),
                      let room = RoomStore.shared.state.value.currentRoom, room.roomID == message.roomID,
                      RoomParticipantStore.create(roomID: room.roomID).state.value.localParticipant?.roomStatus == .inRoom else { return }
                let userID = LoginStore.shared.state.value.loginUserInfo?.userID
                let canPublish = room.roomOwner.userID.isEmpty
                    ? (current.createsRoom && message.creatorID == userID) : room.roomOwner.userID == userID
                if canPublish {
                    self.updateSnapshotFromRoom(message, room: room)
                }
            }.store(in: &current.subscriptions)
    }

    internal func roomChanged(_ room: RoomInfo?) {
        guard let current = session else {
            return
        }
        if let room, room.roomID == current.message.roomID {
            current.lastOwnerID = room.roomOwner.userID
            updateSnapshotFromRoom(current.message, room: room)
            synchronizeMembership(current)
        } else if current.joined {
            finishSession(current, ended: false)
        }
    }

    private func synchronizeMembership(_ current: Session) {
        guard session === current, !current.joined, current.navigation != nil,
              let room = RoomStore.shared.state.value.currentRoom, room.roomID == current.message.roomID,
              let local = RoomParticipantStore.create(roomID: room.roomID).state.value.localParticipant,
              local.roomStatus == .inRoom
        else {
            return
        }
        current.joined = true
        recordAttendance([local.userID], for: current.message)
        current.joinedAt = ProcessInfo.processInfo.systemUptime
        current.lastOwnerID = room.roomOwner.userID
        snapshots[current.message.meetingID]?.busy = false
        updateSnapshotFromRoom(current.message, room: room)
        if current.createsRoom {
            minimize()
            callDirectPeer(in: current)
        }
    }

    internal func publishMeetingInvitation(_ current: Session) {
        guard session === current, !current.sending, !current.announced else {
            return
        }
        if current.announcementAttempted {
            current.message = current.message.refreshedInvitation
        }
        current.announcementAttempted = true
        current.announcementFailed = false
        current.sending = true
        snapshots[current.message.meetingID]?.status = .starting
        snapshots[current.message.meetingID]?.busy = true
        changes.send(current.message.meetingID)
        let generation = accountGeneration
        sendMeetingMessage(current.message, to: current.message.conversationID) { [weak self] success in
            guard let self, self.accountGeneration == generation else {
                return
            }
            current.sending = false
            if success {
                current.announced = true
                if current.endedConfirmed,
                   current.lastOwnerID == LoginStore.shared.state.value.loginUserInfo?.userID {
                    self.notifyEnd(current.message)
                } else if self.session === current, !current.joined {
                    self.connectMeetingPage(current)
                }
                return
            }
            self.snapshots[current.message.meetingID]?.status = .unavailable
            self.snapshots[current.message.meetingID]?.busy = false
            self.changes.send(current.message.meetingID)
            current.announcementFailed = true
            self.showAnnouncementFailure(current)
        }
    }

    internal func prepareForLogout(completion: @escaping (Bool) -> Void) {
        guard operationID == nil, session == nil || session?.joined == true else {
            WindowToastManager.shared.error(meetingText("Busy"), duration: 1.5)
            completion(false)
            return
        }
        guard RoomStore.shared.state.value.currentRoom != nil else {
            completion(true)
            return
        }
        let generation = accountGeneration
        RoomStore.shared.leaveRoom { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.accountGeneration == generation else {
                    completion(false)
                    return
                }
                if case .success = result {
                    if let current = self.session {
                        self.finishSession(current, ended: false)
                    }
                    completion(true)
                } else {
                    WindowToastManager.shared.error(meetingText("StillInMeeting"), duration: 1.5)
                    completion(false)
                }
            }
        }
    }

    internal func finishSession(_ current: Session, ended didEnd: Bool) {
        guard session === current else {
            return
        }
        current.endedConfirmed = didEnd || ended.contains(current.message.meetingID)
        closeSessionPresentation(current)
        session = nil
        snapshots[current.message.meetingID]?.joined = false
        changes.send(current.message.meetingID)
        guard current.joined else {
            return
        }
        confirmEnd(current, generation: accountGeneration)
    }

    private func confirmEnd(_ current: Session, generation: UUID, attempts: Int = 3) {
        guard generation == accountGeneration else {
            return
        }
        if current.endedConfirmed {
            markEnded(current.message)
            if current.announced,
               current.endedAfterLastLeave || current.lastOwnerID == LoginStore.shared.state.value.loginUserInfo?.userID {
                notifyEnd(current.message)
            }
            return
        }
        RoomStore.shared.getRoomInfo(roomID: current.message.roomID) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.accountGeneration == generation else {
                    return
                }
                switch result {
                case .failure(let error) where error.code == 100004:
                    current.endedConfirmed = true
                    current.endedAfterLastLeave = current.lastParticipantCount == 1
                    self.confirmEnd(current, generation: generation)
                    return
                case .success(let room) where room.participantCount == 0 && current.lastParticipantCount == 1
                    && (self.groupStateSync.lastReceivedState(for: current.message.meetingID)?.participantCount ?? 1) <= 1:
                    current.endedConfirmed = true
                    current.endedAfterLastLeave = true
                    self.confirmEnd(current, generation: generation)
                    return
                case .success(let room):
                    self.updateSnapshotFromRoom(current.message, room: room)
                case .failure:
                    break
                }
                if attempts > 1 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                        self?.confirmEnd(current, generation: generation, attempts: attempts - 1)
                    }
                }
            }
        }
    }
}
