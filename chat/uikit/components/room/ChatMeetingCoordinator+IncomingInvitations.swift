import UIKit
import AtomicXCore

extension ChatMeetingCoordinator {
    internal func handleRoomEvent(_ event: RoomEvent) {
        switch event {
        case .onCallReceived(let room, let call, let payload):
            receiveInvitation(room: room, call: call, payload: payload)
        case .onCallCancelled(let room, let call), .onCallRevokedByAdmin(let room, let call, _):
            dismissIncomingRoom(room.roomID, callerID: call.caller.userID)
            handleOutgoingCallFinished(roomID: room.roomID, call: call)
        case .onCallAccepted(let room, let call):
            handleOutgoingCallFinished(roomID: room.roomID, call: call)
        case .onCallTimeout(let room, let call):
            dismissIncomingRoom(room.roomID, callerID: call.caller.userID)
            handleUnansweredCall(roomID: room.roomID, call: call)
        case .onCallRejected(let room, let call, _):
            handleUnansweredCall(roomID: room.roomID, call: call)
        case .onCallHandledByOtherDevice(let room, _):
            dismissIncomingRoom(room.roomID)
        case .onRoomEnded(let room):
            dismissIncomingRoom(room.roomID)
            guard let message = knownMeetings[room.roomID] else { return }
            markEnded(message)
            if let current = session, current.message.roomID == room.roomID {
                if current.announced, message.directPeerID != nil { notifyEnd(current.message) }
                finishSession(current, ended: true)
            } else if message.directPeerID != nil {
                notifyEnd(message)
            }
        default:
            break
        }
    }

    private func receiveInvitation(room: RoomInfo, call: RoomCall, payload: String) {
        let login = LoginStore.shared.state.value
        synchronizeAccount(login)
        let appID = LoginStore.shared.sdkAppID
        guard login.loginStatus == .logined, appID > 0, !call.callee.userID.isEmpty,
              !call.caller.userID.isEmpty, call.caller.userID != call.callee.userID else { return }
        let message: ChatMeetingMessage
        if ChatMeetingContactInvitation.matches(payload, roomID: room.roomID) {
            guard let local = ChatMeetingMessage.roomOnly(roomID: room.roomID, title: room.roomName,
                                                        ownerID: room.roomOwner.userID, ownerName: room.roomOwner.userName) else { return }
            message = local
        } else {
            guard let decoded = ChatMeetingMessage.decode(payload), decoded.businessID == ChatMeetingMessage.invitationID,
                  decoded.roomID == room.roomID else { return }
            if let peerID = decoded.directPeerID {
                guard peerID == call.callee.userID,
                      room.roomOwner.userID.isEmpty || room.roomOwner.userID == call.caller.userID,
                      let local = decoded.directInvitation(for: call.callee.userID, from: call.caller.userID) else { return }
                message = local
            } else {
                message = decoded
            }
        }
        let incoming = IncomingInvitation(message: message, room: room, caller: call.caller,
                                          account: "\(appID):\(call.callee.userID)",
                                          expiresAt: ProcessInfo.processInfo.systemUptime + TimeInterval(Self.invitationTimeout))
        if account.isEmpty {
            deferredInvitation = incoming
            DispatchQueue.main.asyncAfter(deadline: .now() + TimeInterval(Self.invitationTimeout)) { [weak self, weak incoming] in
                if let incoming, self?.deferredInvitation === incoming { self?.deferredInvitation = nil }
            }
        } else if incoming.account == account {
            deferredInvitation = nil
            activateIncomingInvitation(incoming)
        }
    }

    internal func openPushInvitation(_ payload: ChatMeetingPushInvitation, accountID: String?) {
        synchronizeAccount(LoginStore.shared.state.value)
        if incomingInvitation?.room.roomID == payload.roomID || pushInvitation?.responding == true { return }
        if let pending = pushInvitation, pending.payload.roomID == payload.roomID, pending.accountID == accountID { return }
        clearPushInvitation()
        let invitation = PushInvitation(payload: payload, accountID: accountID)
        pushInvitation = invitation
        DispatchQueue.main.asyncAfter(deadline: .now() + TimeInterval(Self.invitationTimeout)) { [weak self, weak invitation] in
            guard let self, let invitation, self.pushInvitation === invitation, !invitation.responding else { return }
            self.clearPushInvitation()
        }
        resumeIncomingInvitation()
    }

    internal func resumeIncomingInvitation() {
        synchronizeAccount(LoginStore.shared.state.value)
        if !account.isEmpty, let incoming = deferredInvitation,
           pushInvitation?.responding != true || pushInvitation?.payload.roomID != incoming.room.roomID {
            deferredInvitation = nil
            activateIncomingInvitation(incoming)
        }
        showIncomingInvitation()
        showPushInvitation()
    }

    internal func activateIncomingInvitation(_ invitation: IncomingInvitation) {
        let roomID = invitation.room.roomID
        let message = invitation.message
        let hasConversation = !message.conversationID.isEmpty
        guard invitation.account == account, invitation.expiresAt > ProcessInfo.processInfo.systemUptime,
              !ended.contains(message.meetingID),
              !hasConversation || message.isCompatible(with: knownMeetings[roomID]) else { return }
        if message.directPeerID != nil, message.creatorID == invitation.caller.userID {
            recordAttendance([message.creatorID], for: message)
        }
        if pushInvitation?.payload.roomID == roomID, pushInvitation?.responding == true {
            deferredInvitation = invitation
            return
        }
        if let incoming = incomingInvitation, incoming.room.roomID == roomID {
            if incoming.caller.userID == invitation.caller.userID || operationID != nil { return }
            clearIncomingInvitation()
        }
        if RoomStore.shared.state.value.currentRoom?.roomID == roomID { return }
        guard incomingInvitation == nil, session == nil, operationID == nil,
              RoomStore.shared.state.value.currentRoom == nil, CallStore.shared.state.value.selfInfo.status == .none else {
            RoomStore.shared.rejectCall(roomID: roomID, reason: .inOtherRoom, completion: nil)
            return
        }
        if let pending = pushInvitation {
            if pending.payload.roomID == roomID {
                clearPushInvitation()
            } else {
                hidePushInvitation(pending)
            }
        }
        incomingInvitation = invitation
        if hasConversation { knownMeetings[roomID] = message }
        showIncomingInvitation()
        if message.hasGroupContext { refreshGroupState(message, generation: accountGeneration) }
    }

    private func showIncomingInvitation() {
        guard let incoming = incomingInvitation, incoming.window == nil, operationID == nil else { return }
        guard incoming.expiresAt > ProcessInfo.processInfo.systemUptime else {
            clearIncomingInvitation()
            return
        }
        guard let source = invitationSourceWindow(), let scene = source.windowScene else { return }
        let title = incoming.room.roomName.isEmpty ? incoming.message.title : incoming.room.roomName
        let controller = ChatMeetingIncomingController(roomTitle: title)
        controller.onAccept = { [weak self, weak incoming] in
            if let incoming { self?.acceptInvitation(incoming) }
        }
        controller.onDecline = { [weak self, weak incoming] in
            guard let self, let incoming, self.incomingInvitation === incoming, self.operationID == nil else { return }
            self.clearIncomingInvitation()
            RoomStore.shared.rejectCall(roomID: incoming.room.roomID, reason: .rejected, completion: nil)
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.rootViewController = controller
        incoming.sourceWindow = source
        incoming.controller = controller
        incoming.window = window
        updateIncomingDetails()
        window.makeKeyAndVisible()
    }

    private func invitationSourceWindow() -> UIWindow? {
        guard !account.isEmpty, UIApplication.shared.applicationState == .active else { return nil }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }.flatMap(\.windows)
            .first { $0.isKeyWindow && ChatRoomModule.canPresentInvitation(in: $0) }
    }

    private func showPushInvitation() {
        guard let invitation = pushInvitation, invitation.window == nil, incomingInvitation == nil,
              operationID == nil, session == nil, RoomStore.shared.state.value.currentRoom == nil,
              CallStore.shared.state.value.selfInfo.status == .none,
              !account.isEmpty, let userID = LoginStore.shared.state.value.loginUserInfo?.userID else { return }
        guard invitation.accountID == nil || invitation.accountID == userID,
              invitation.expiresAt > ProcessInfo.processInfo.systemUptime else {
            clearPushInvitation()
            return
        }
        let payload = invitation.payload
        let message = knownMeetings[payload.roomID]
        if let message, ended.contains(message.meetingID) {
            clearPushInvitation()
            return
        }
        guard let source = invitationSourceWindow(), let scene = source.windowScene else { return }
        let title = payload.title.isEmpty ? message?.title ?? meetingText("Meeting") : payload.title
        let controller = ChatMeetingIncomingController(roomTitle: title)
        controller.setDetails(caller: "", owner: payload.ownerName, count: payload.memberCount)
        controller.onAccept = { [weak self, weak invitation] in
            if let invitation { self?.acceptPushInvitation(invitation) }
        }
        controller.onDecline = { [weak self, weak invitation] in
            guard let self, let invitation else { return }
            self.synchronizeAccount(LoginStore.shared.state.value)
            guard self.pushInvitation === invitation, self.operationID == nil, !self.account.isEmpty else { return }
            self.clearPushInvitation()
            RoomStore.shared.rejectCall(roomID: payload.roomID, reason: .rejected, completion: nil)
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.rootViewController = controller
        invitation.controller = controller
        invitation.window = window
        invitation.sourceWindow = source
        window.makeKeyAndVisible()
    }

    internal func openAcceptedRoom(_ roomID: String, from source: UIWindow, alreadyJoined: Bool) {
        let room = RoomStore.shared.state.value.currentRoom
        let currentRoom = room?.roomID == roomID ? room : nil
        guard source.isKeyWindow,
              let message = ChatMeetingMessage.roomOnly(roomID: roomID, title: currentRoom?.roomName ?? "",
                                                        ownerID: currentRoom?.roomOwner.userID ?? "",
                                                        ownerName: currentRoom?.roomOwner.userName ?? ""),
              !ended.contains(message.meetingID) else {
            if alreadyJoined { RoomStore.shared.leaveRoom(completion: nil) }
            return
        }
        open(message, createsRoom: false, source: source, attachesToJoinedRoom: alreadyJoined)
    }

    internal func clearPushInvitation() {
        guard let invitation = pushInvitation else { return }
        pushInvitation = nil
        hidePushInvitation(invitation)
    }

    private func hidePushInvitation(_ invitation: PushInvitation) {
        let wasKey = invitation.window?.isKeyWindow == true
        invitation.window?.isHidden = true
        invitation.window?.rootViewController = nil
        invitation.window = nil
        invitation.controller = nil
        if wasKey { invitation.sourceWindow?.makeKey() }
    }

    internal func updateIncomingDetails() {
        guard let incoming = incomingInvitation, let controller = incoming.controller else { return }
        let message = incoming.message
        let owner = incoming.room.roomOwner
        let ownerID = owner.userID.isEmpty ? message.creatorID : owner.userID
        let caller = incoming.caller
        let people = displayPeople([
            ChatMeetingPerson(id: caller.userID, name: caller.userName),
            ChatMeetingPerson(id: ownerID, name: owner.userName.isEmpty && ownerID == message.creatorID ? message.creatorName : owner.userName)
        ], for: message)
        let count = incoming.room.participantCount > 0 ? incoming.room.participantCount : recentGroupParticipantCount(for: message) ?? 0
        controller.setDetails(caller: people[0].displayName(), owner: people[1].displayName(), count: count)
    }

    internal func acceptInvitation(_ incoming: IncomingInvitation) {
        guard incomingInvitation === incoming, operationID == nil else { return }
        guard !ended.contains(incoming.message.meetingID), canEnter(accepting: incoming) else {
            if incomingInvitation === incoming {
                clearIncomingInvitation()
                RoomStore.shared.rejectCall(roomID: incoming.room.roomID, reason: .inOtherRoom, completion: nil)
            }
            return
        }
        let request = UUID()
        let generation = accountGeneration
        operationID = request
        incoming.controller?.setResponding(true)
        let roomID = incoming.room.roomID
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.roomQueryTimeout * 2) { [weak self, weak incoming] in
            guard let self, self.accountGeneration == generation, self.operationID == request else { return }
            self.operationID = nil
            if let incoming, self.incomingInvitation === incoming {
                self.clearIncomingInvitation()
                WindowToastManager.shared.error(meetingText("QueryFailed"), duration: 1.5)
            }
        }
        RoomStore.shared.acceptCall(roomID: roomID) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.accountGeneration == generation else { return }
                guard self.operationID == request else {
                    if case .success = result, self.operationID == nil, self.session == nil,
                       RoomStore.shared.state.value.currentRoom?.roomID == roomID {
                        RoomStore.shared.leaveRoom(completion: nil)
                    }
                    return
                }
                self.operationID = nil
                let stillPending = self.incomingInvitation === incoming
                let source = incoming.sourceWindow
                if stillPending { self.clearIncomingInvitation() }
                switch result {
                case .success:
                    self.openAcceptedInvitation(incoming, source: source, stillPending: stillPending)
                case .failure:
                    if stillPending { WindowToastManager.shared.error(meetingText("QueryFailed"), duration: 1.5) }
                }
            }
        }
    }

    private func openAcceptedInvitation(_ incoming: IncomingInvitation, source: UIWindow?, stillPending: Bool) {
        let roomID = incoming.room.roomID
        let joinedRoomID = RoomStore.shared.state.value.currentRoom?.roomID
        let alreadyJoined = joinedRoomID == roomID
        let message = incoming.message.resolvingRoomOnly(with: knownMeetings[roomID])
        guard stillPending, !ended.contains(message.meetingID),
              let source, source.windowScene != nil else {
            if alreadyJoined { RoomStore.shared.leaveRoom(completion: nil) }
            return
        }
        guard joinedRoomID == nil || alreadyJoined else {
            WindowToastManager.shared.error(meetingText("Busy"), duration: 1.5)
            return
        }
        open(message, createsRoom: false, source: source, attachesToJoinedRoom: alreadyJoined)
    }

    internal func dismissIncomingRoom(_ roomID: String, callerID: String? = nil) {
        if pushInvitation?.payload.roomID == roomID { clearPushInvitation() }
        if let deferred = deferredInvitation, deferred.room.roomID == roomID,
           callerID == nil || deferred.caller.userID == callerID {
            deferredInvitation = nil
        }
        guard let incoming = incomingInvitation, incoming.room.roomID == roomID,
              callerID == nil || incoming.caller.userID == callerID else { return }
        clearIncomingInvitation()
    }

    internal func clearIncomingInvitation() {
        guard let incoming = incomingInvitation else { return }
        incomingInvitation = nil
        let wasKey = incoming.window?.isKeyWindow == true
        incoming.window?.isHidden = true
        incoming.window?.rootViewController = nil
        incoming.window = nil
        incoming.controller = nil
        if wasKey { incoming.sourceWindow?.makeKey() }
    }
}
