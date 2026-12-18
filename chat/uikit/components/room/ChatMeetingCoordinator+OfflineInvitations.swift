import UIKit
import AtomicXCore

extension ChatMeetingCoordinator {
    internal func acceptPushInvitation(_ invitation: PushInvitation) {
        guard pushInvitation === invitation, operationID == nil else { return }
        guard invitation.expiresAt > ProcessInfo.processInfo.systemUptime else {
            clearPushInvitation()
            WindowToastManager.shared.error(meetingText("Invalid"), duration: 1.5)
            return
        }
        guard canEnter(), pushInvitation === invitation else { return }
        let roomID = invitation.payload.roomID
        let request = UUID()
        let generation = accountGeneration
        operationID = request
        invitation.responding = true
        invitation.controller?.setResponding(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.roomQueryTimeout * 2) { [weak self, weak invitation] in
            guard let self, self.accountGeneration == generation, self.operationID == request else { return }
            self.operationID = nil
            if let invitation, self.pushInvitation === invitation {
                self.clearPushInvitation()
                WindowToastManager.shared.error(meetingText("QueryFailed"), duration: 1.5)
                self.resumeIncomingInvitation()
            }
        }
        RoomStore.shared.acceptCall(roomID: roomID) { [weak self] result in
            DispatchQueue.main.async {
                self?.completePushAcceptance(result, invitation: invitation, request: request, generation: generation)
            }
        }
    }

    private func completePushAcceptance(_ result: Result<Void, ErrorInfo>, invitation: PushInvitation,
                                        request: UUID, generation: UUID) {
        let roomID = invitation.payload.roomID
        guard accountGeneration == generation else { return }
        let roomStore = RoomStore.shared
        let joinedRoomID = roomStore.state.value.currentRoom?.roomID
        guard operationID == request else {
            if case .success = result, joinedRoomID == roomID, operationID == nil, session == nil {
                roomStore.leaveRoom(completion: nil)
            }
            return
        }
        let stillPending = pushInvitation === invitation
        let live = deferredInvitation.flatMap { $0.room.roomID == roomID ? $0 : nil }
        if case .failure(let error) = result, error.code == -2311, stillPending,
           live.map({ $0.expiresAt > ProcessInfo.processInfo.systemUptime }) != true {
            joinFromPendingPushInvitation(invitation, request: request, generation: generation)
            return
        }
        operationID = nil
        let source = invitation.sourceWindow
        if stillPending { clearPushInvitation() }
        if live != nil { deferredInvitation = nil }
        switch result {
        case .success:
            let known = knownMeetings[roomID]
            let message = live?.message.resolvingRoomOnly(with: known) ?? known
            openAcceptedPushRoom(roomID, message: message, source: source,
                                 stillPending: stillPending, joinedRoomID: joinedRoomID)
        case .failure(let error):
            guard stillPending else { return }
            if let live, live.expiresAt > ProcessInfo.processInfo.systemUptime {
                activateIncomingInvitation(live)
            } else {
                WindowToastManager.shared.error(
                    meetingText(error.code == -2311 ? "Invalid" : "QueryFailed"), duration: 1.5
                )
            }
        }
    }

    private func openAcceptedPushRoom(_ roomID: String, message: ChatMeetingMessage?, source: UIWindow?,
                                      stillPending: Bool, joinedRoomID: String?) {
        let roomStore = RoomStore.shared
        let alreadyJoined = joinedRoomID == roomID
        guard stillPending, let source, source.windowScene != nil else {
            if alreadyJoined { roomStore.leaveRoom(completion: nil) }
            return
        }
        guard joinedRoomID == nil || alreadyJoined else {
            WindowToastManager.shared.error(meetingText("Busy"), duration: 1.5)
            return
        }
        if let message {
            guard !ended.contains(message.meetingID) else {
                if alreadyJoined { roomStore.leaveRoom(completion: nil) }
                return
            }
            open(message, createsRoom: false, source: source, attachesToJoinedRoom: alreadyJoined)
        } else {
            openAcceptedRoom(roomID, from: source, alreadyJoined: alreadyJoined)
        }
    }

    private func joinFromPendingPushInvitation(_ invitation: PushInvitation, request: UUID, generation: UUID,
                                               cursor: String? = nil, visited: Set<String> = []) {
        let login = LoginStore.shared.state.value
        guard pushInvitation === invitation, operationID == request, accountGeneration == generation,
              login.loginStatus == .logined, let userID = login.loginUserInfo?.userID,
              account == "\(LoginStore.shared.sdkAppID):\(userID)", !userID.isEmpty,
              invitation.accountID == nil || invitation.accountID == userID else { return }
        let roomID = invitation.payload.roomID
        RoomStore.shared.getPendingCalls(roomID: roomID, cursor: cursor) { [weak self] result in
            DispatchQueue.main.async {
                self?.completePendingCallLookup(result, invitation: invitation, userID: userID,
                                                request: request, generation: generation, visited: visited)
            }
        }
    }

    private func completePendingCallLookup(_ result: Result<([RoomCall], String), ErrorInfo>,
                                           invitation: PushInvitation, userID: String, request: UUID,
                                           generation: UUID, visited: Set<String>) {
        let roomID = invitation.payload.roomID
        synchronizeAccount(LoginStore.shared.state.value)
        guard accountGeneration == generation, operationID == request else { return }
        guard pushInvitation === invitation else {
            operationID = nil
            return
        }

        guard invitation.expiresAt > ProcessInfo.processInfo.systemUptime else {
            failPendingInvitation("Invalid")
            return
        }
        if let live = deferredInvitation, live.room.roomID == roomID,
           live.account == account, live.expiresAt > ProcessInfo.processInfo.systemUptime {
            operationID = nil
            clearPushInvitation()
            resumeIncomingInvitation()
            if incomingInvitation === live { acceptInvitation(live) }
            return
        }
        guard case .success(let (calls, nextCursor)) = result else {
            failPendingInvitation("QueryFailed")
            return
        }
        guard calls.contains(where: { $0.callee.userID == userID && $0.status == .calling }) else {
            if !nextCursor.isEmpty, !visited.contains(nextCursor), visited.count < 10 {
                joinFromPendingPushInvitation(invitation, request: request, generation: generation,
                                                   cursor: nextCursor, visited: visited.union([nextCursor]))
            } else {
                failPendingInvitation("Invalid")
            }
            return
        }
        openVerifiedPushInvitation(invitation)
    }

    private func openVerifiedPushInvitation(_ invitation: PushInvitation) {
        let roomID = invitation.payload.roomID
        guard let source = invitation.sourceWindow, source.windowScene != nil else {
            failPendingInvitation("QueryFailed")
            return
        }
        let message = knownMeetings[roomID]
        if let message, ended.contains(message.meetingID) {
            failPendingInvitation("Ended")
            return
        }
        operationID = nil
        guard canEnter(), pushInvitation === invitation else {
            invitation.responding = false
            invitation.controller?.setResponding(false)
            return
        }
        clearPushInvitation()
        if let message {
            open(message, createsRoom: false, source: source)
        } else {
            openAcceptedRoom(roomID, from: source, alreadyJoined: false)
        }
    }

    private func failPendingInvitation(_ notice: String) {
        operationID = nil
        clearPushInvitation()
        WindowToastManager.shared.error(meetingText(notice), duration: 1.5)
        resumeIncomingInvitation()
    }
}
