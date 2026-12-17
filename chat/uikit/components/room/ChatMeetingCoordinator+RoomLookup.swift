import UIKit
import AtomicXCore

extension ChatMeetingCoordinator {
    internal func markQueryUnavailable(_ message: ChatMeetingMessage) {
        var value = snapshot(for: message)
        guard !value.joined, !ended.contains(message.meetingID) else { return }
        value.status = .unavailable
        value.participantCount = nil
        value.busy = false
        snapshots[message.meetingID] = value
        changes.send(message.meetingID)
    }

    private func handleMissingRoom(_ message: ChatMeetingMessage, remaining: Int, missingCount: Int) {
        guard !ended.contains(message.meetingID), !snapshot(for: message).joined else { return }
        if missingCount >= 3, Date().timeIntervalSince1970 - message.createdAt >= 30 {
            markEnded(message)
            return
        }
        markQueryUnavailable(message)
        retryRoomQuery(message, remaining: remaining, missingCount: missingCount)
    }

    private func beginRoomQuery(_ message: ChatMeetingMessage, request: UUID, generation: UUID) {
        roomQueries[message.meetingID] = request
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.roomQueryTimeout) { [weak self] in
            guard let self, self.finishRoomQuery(message, request: request, generation: generation) else { return }
            let joining = self.operationID == request
            if joining { self.operationID = nil }
            self.markQueryUnavailable(message)
            if joining && !self.ended.contains(message.meetingID) {
                WindowToastManager.shared.error(meetingText("QueryFailed"), duration: 1.5)
            }
        }
    }

    private func finishRoomQuery(_ message: ChatMeetingMessage, request: UUID, generation: UUID) -> Bool {
        guard accountGeneration == generation, roomQueries[message.meetingID] == request else { return false }
        roomQueries.removeValue(forKey: message.meetingID)
        lastRefresh[message.meetingID] = Date()
        return true
    }

    private func retryRoomQuery(_ message: ChatMeetingMessage, remaining: Int, missingCount: Int = 0) {
        guard remaining > 0 else { return }
        let generation = accountGeneration
        let refreshedAt = lastRefresh[message.meetingID]
        let delay: TimeInterval = remaining == 2 ? 2 : 4
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, generation == self.accountGeneration,
                  self.lastRefresh[message.meetingID] == refreshedAt,
                  self.roomQueries[message.meetingID] == nil, UIApplication.shared.applicationState == .active else { return }
            let value = self.snapshot(for: message)
            let shouldRetry = missingCount > 0 ? value.status == .unavailable
                : value.status == .running && value.participantCount == nil && self.recentGroupParticipantCount(for: message) == nil
            guard !value.joined, shouldRetry else { return }
            self.refresh(message, force: true, countRetries: remaining - 1, missingCount: missingCount)
        }
    }

    internal func refresh(_ message: ChatMeetingMessage, force: Bool = false) {
        refresh(message, force: force, countRetries: 2, missingCount: 0)
    }

    private func refresh(_ message: ChatMeetingMessage, force: Bool, countRetries: Int, missingCount: Int) {
        synchronizeAccount(LoginStore.shared.state.value)
        guard !account.isEmpty, message.isCompatible(with: knownMeetings[message.roomID]) else { return }
        knownMeetings[message.roomID] = message
        if ended.contains(message.meetingID) {
            refreshAttendance(message)
            return
        }
        guard roomQueries[message.meetingID] == nil else { return }
        if session?.message.meetingID == message.meetingID, session?.joined == false {
            return
        }
        if let room = RoomStore.shared.state.value.currentRoom, room.roomID == message.roomID {
            updateSnapshotFromRoom(message, room: room)
            return
        }
        if !force, let date = lastRefresh[message.meetingID], Date().timeIntervalSince(date) < 15 {
            return
        }
        let generation = accountGeneration
        let request = UUID()
        beginRoomQuery(message, request: request, generation: generation)
        refreshGroupState(message, generation: generation)
        RoomStore.shared.getRoomInfo(roomID: message.roomID) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.finishRoomQuery(message, request: request, generation: generation) else {
                    return
                }
                switch result {
                case .success(let room):
                    self.updateSnapshotFromRoom(message, room: room)
                    self.retryRoomQuery(message, remaining: countRetries)
                case .failure(let error):
                    if error.code == 100004 {
                        self.handleMissingRoom(message, remaining: countRetries, missingCount: missingCount + 1)
                    } else {
                        self.markQueryUnavailable(message)
                    }
                }
            }
        }
    }

    internal func join(_ message: ChatMeetingMessage, from controller: UIViewController) {
        if let current = session, current.message.meetingID == message.meetingID {
            guard message.isCompatible(with: current.message) else { return }
            if current.joined {
                restore()
            } else if current.navigation == nil, !current.sending {
                publishMeetingInvitation(current)
            }
            return
        }
        guard canEnter(), !ended.contains(message.meetingID),
              message.isCompatible(with: knownMeetings[message.roomID]) else { return }
        let request = UUID()
        operationID = request
        beginRoomQuery(message, request: request, generation: accountGeneration)
        knownMeetings[message.roomID] = message
        var value = snapshot(for: message)
        value.busy = true
        snapshots[message.meetingID] = value
        changes.send(message.meetingID)
        queryRoomForJoin(message, from: controller, request: request, generation: accountGeneration, retry: 0)
    }

    private func queryRoomForJoin(_ message: ChatMeetingMessage, from controller: UIViewController?,
                                  request: UUID, generation: UUID, retry: Int) {
        guard operationID == request, accountGeneration == generation, roomQueries[message.meetingID] == request else { return }
        guard let controller, controller.viewIfLoaded?.window?.windowScene?.activationState == .foregroundActive,
              !ended.contains(message.meetingID) else {
            finishCardJoin(message, request: request, generation: generation)
            return
        }
        RoomStore.shared.getRoomInfo(roomID: message.roomID) { [weak self, weak controller] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.synchronizeAccount(LoginStore.shared.state.value)
                guard self.operationID == request, self.accountGeneration == generation,
                      self.roomQueries[message.meetingID] == request else { return }
                guard let controller, controller.viewIfLoaded?.window?.windowScene?.activationState == .foregroundActive,
                      !self.ended.contains(message.meetingID) else {
                    self.finishCardJoin(message, request: request, generation: generation)
                    return
                }
                if case .failure(let error) = result,
                   let delay = Self.cardJoinRetryDelay(code: error.code, age: Date().timeIntervalSince1970 - message.createdAt, retry: retry) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak controller] in
                        guard let self else { return }
                        self.synchronizeAccount(LoginStore.shared.state.value)
                        self.queryRoomForJoin(message, from: controller, request: request, generation: generation, retry: retry + 1)
                    }
                    return
                }
                self.finishCardJoin(message, request: request, generation: generation)
                switch result {
                case .success(let room):
                    self.joinAvailableRoom(room, for: message, from: controller)
                case .failure:
                    self.markQueryUnavailable(message)
                    WindowToastManager.shared.error(meetingText("QueryFailed"), duration: 1.5)
                }
            }
        }
    }

    internal static func cardJoinRetryDelay(code: Int, age: TimeInterval, retry: Int) -> TimeInterval? {
        guard code == 100004, age >= -5, age < 30 else { return nil }
        switch retry {
        case 0: return 0.5
        case 1: return 1.5
        default: return nil
        }
    }

    private func finishCardJoin(_ message: ChatMeetingMessage, request: UUID, generation: UUID) {
        guard operationID == request, finishRoomQuery(message, request: request, generation: generation) else { return }
        operationID = nil
        snapshots[message.meetingID]?.busy = false
        changes.send(message.meetingID)
    }

    internal func cancelCardJoinIfPending(_ message: ChatMeetingMessage) {
        guard let request = operationID else { return }
        finishCardJoin(message, request: request, generation: accountGeneration)
    }

    private func joinAvailableRoom(_ room: RoomInfo, for message: ChatMeetingMessage, from controller: UIViewController?) {
        updateSnapshotFromRoom(message, room: room)
        guard !ended.contains(message.meetingID) else {
            WindowToastManager.shared.error(meetingText("Ended"), duration: 1.5)
            return
        }
        guard isJoinableRoom(room, for: message) else {
            WindowToastManager.shared.error(meetingText("QueryFailed"), duration: 1.5)
            return
        }
        guard let controller, canEnter() else {
            return
        }
        open(message, createsRoom: false, from: controller)
    }

    private func isJoinableRoom(_ room: RoomInfo, for message: ChatMeetingMessage) -> Bool {
        room.roomID == message.roomID
    }

    internal func recentGroupParticipantCount(for message: ChatMeetingMessage) -> Int? {
        guard message.hasGroupContext,
              let state = groupStateSync.lastReceivedState(for: message.meetingID), state.isValid, !state.ended,
              state.roomID == message.roomID else { return nil }
        let age = Date().timeIntervalSince1970 - state.updatedAt
        guard age >= -5, age < 30 else { return nil }
        return state.participantCount
    }

    internal func updateSnapshotFromRoom(_ message: ChatMeetingMessage, room: RoomInfo) {
        guard !ended.contains(message.meetingID) else {
            return
        }
        if room.roomID == message.roomID, !room.roomOwner.userID.isEmpty {
            attendancePublishers[attendanceKey(message)] = room.roomOwner.userID
        }
        var value = snapshot(for: message)
        if let current = session, current.message.roomID == message.roomID, room.roomID == message.roomID {
            value.status = current.createsRoom && !current.joined ? .starting : .running
            let count = max(room.participantCount, current.participantIDs.count, current.joined ? 1 : 0)
            if count > 0 {
                current.lastParticipantCount = count
                value.participantCount = count
            }
        } else {
            let canJoin = isJoinableRoom(room, for: message)
            value.status = canJoin ? .running : .unavailable
            value.participantCount = canJoin
                ? (room.participantCount > 0 ? room.participantCount : recentGroupParticipantCount(for: message)) : nil
            if !canJoin { value.participants = [] }
        }
        if value.participants.isEmpty {
            value.participants = [ChatMeetingPerson(
                id: room.roomOwner.userID,
                name: room.roomOwner.userName,
                avatar: room.roomOwner.avatarURL
            )]
        }
        snapshots[message.meetingID] = value
        changes.send(message.meetingID)
        if let current = session, current.joined, current.message.meetingID == message.meetingID {
            queueGroupState(message)
        }
    }
}
