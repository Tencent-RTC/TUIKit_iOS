import Foundation

internal struct ChatMeetingMessage: Codable, Equatable {
    static let invitationID = "demo.meeting.invitation"
    static let endedID = "demo.meeting.ended"

    let businessID: String
    let version: Int
    let meetingID: String
    let roomID: String
    let conversationID: String
    let creatorID: String
    let creatorName: String
    let title: String
    let createdAt: TimeInterval
    var attendeeIDs: [String]? = nil

    static func create(conversationID: String, userID: String, name: String) -> Self {
        let identifier = UUID().uuidString.lowercased()
        return Self(
            businessID: invitationID, version: 1, meetingID: identifier,
            roomID: "chat_" + identifier.replacingOccurrences(of: "-", with: ""),
            conversationID: conversationID, creatorID: userID, creatorName: name,
            title: String(format: meetingText("TitleFormat"), name),
            createdAt: Date().timeIntervalSince1970
        )
    }

    static func peerID(in conversationID: String) -> String? {
        let prefix = "c2c_"
        guard conversationID.hasPrefix(prefix) else { return nil }
        let peer = String(conversationID.dropFirst(prefix.count))
        return !peer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && peer.utf8.count <= 256 ? peer : nil
    }

    var directPeerID: String? { Self.peerID(in: conversationID) }
    var hasGroupContext: Bool { conversationID.hasPrefix("group_") && conversationID.count > 6 }

    var inRoomInvitationPayload: String? {
        hasGroupContext ? encoded : ChatMeetingContactInvitation.encode(roomID: roomID)
    }

    static func roomOnly(roomID: String, title: String, ownerID: String, ownerName: String) -> Self? {
        guard let meetingID = ChatMeetingContactInvitation.meetingID(for: roomID) else { return nil }
        return Self(businessID: invitationID, version: 1, meetingID: meetingID, roomID: roomID, conversationID: "",
                    creatorID: ownerID, creatorName: ownerName, title: title.isEmpty ? meetingText("Meeting") : title,
                    createdAt: Date().timeIntervalSince1970)
    }

    func resolvingRoomOnly(with known: Self?) -> Self {
        guard conversationID.isEmpty, let known, known.roomID == roomID,
              known.meetingID == meetingID, known.directPeerID != nil, known.businessID == Self.invitationID else { return self }
        return known
    }

    func directInvitation(for accountID: String, from senderID: String) -> Self? {
        guard businessID == Self.invitationID else { return nil }
        return localDirectMessage(for: accountID, from: senderID)
    }

    private func localDirectMessage(for accountID: String, from senderID: String) -> Self? {
        guard let recipientID = directPeerID,
              !accountID.isEmpty, senderID == creatorID, senderID != recipientID else { return nil }
        if accountID == senderID { return self }
        guard accountID == recipientID else { return nil }
        return Self(businessID: businessID, version: version, meetingID: meetingID, roomID: roomID,
                    conversationID: "c2c_" + senderID, creatorID: creatorID, creatorName: creatorName,
                    title: title, createdAt: createdAt)
    }

    func directCard(for accountID: String, senderID: String, messagePeerID: String,
                    conversationID: String?, isSentBySelf: Bool) -> Self? {
        guard businessID == Self.invitationID,
              let local = localDirectIMMessage(for: accountID, senderID: senderID, messagePeerID: messagePeerID,
                                               isSentBySelf: isSentBySelf), local.conversationID == conversationID else { return nil }
        return local
    }

    func directEndNotice(for accountID: String, senderID: String, messagePeerID: String, isSentBySelf: Bool) -> Self? {
        guard businessID == Self.endedID, attendeeIDs == nil else { return nil }
        return localDirectIMMessage(for: accountID, senderID: senderID, messagePeerID: messagePeerID, isSentBySelf: isSentBySelf)
    }

    private func localDirectIMMessage(for accountID: String, senderID: String, messagePeerID: String, isSentBySelf: Bool) -> Self? {
        guard isSentBySelf == (senderID == accountID), let local = localDirectMessage(for: accountID, from: senderID),
              local.directPeerID == messagePeerID else { return nil }
        return local
    }

    func isCompatible(with known: Self?) -> Bool {
        guard let known, !known.conversationID.isEmpty,
              directPeerID != nil || known.directPeerID != nil else { return true }
        return conversationID == known.conversationID && creatorID == known.creatorID && meetingID == known.meetingID
    }

    var endNotice: Self { endNotice(attendees: []) }

    func endNotice(attendees: [String]) -> Self {
        var notice = Self(
            businessID: Self.endedID,
            version: version,
            meetingID: meetingID,
            roomID: roomID,
            conversationID: conversationID,
            creatorID: creatorID,
            creatorName: creatorName,
            title: title,
            createdAt: createdAt
        )
        var seen = Set<String>()
        let ids = attendees.filter { !$0.isEmpty && $0.utf8.count <= 256 && seen.insert($0).inserted }
        if !ids.isEmpty { notice.attendeeIDs = ids }
        if (notice.encoded?.utf8.count ?? Int.max) > 12 * 1024 { notice.attendeeIDs = nil }
        return notice
    }

    var refreshedInvitation: Self {
        Self(
            businessID: businessID,
            version: version,
            meetingID: meetingID,
            roomID: roomID,
            conversationID: conversationID,
            creatorID: creatorID,
            creatorName: creatorName,
            title: title,
            createdAt: Date().timeIntervalSince1970
        )
    }

    var encoded: String? {
        guard let data = try? JSONEncoder().encode(self) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func decode(_ json: String) -> Self? {
        guard json.utf8.count <= 12 * 1024, let data = json.data(using: .utf8),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.version == 1, [invitationID, endedID].contains(value.businessID),
              let uuid = UUID(uuidString: value.meetingID),
              value.roomID == "chat_" + uuid.uuidString.lowercased().replacingOccurrences(of: "-", with: ""),
              (value.conversationID.hasPrefix("group_") && value.conversationID.count > 6)
                  || (value.directPeerID != nil && value.directPeerID != value.creatorID && value.attendeeIDs == nil),
              !value.creatorID.isEmpty, value.creatorID.utf8.count <= 256,
              !value.title.isEmpty, value.title.count <= 512,
              value.createdAt.isFinite, value.createdAt > 0,
              value.attendeeIDs.map({ ids in
                  value.businessID == endedID && ids.allSatisfy { !$0.isEmpty && $0.utf8.count <= 256 }
              }) ?? true else {
            return nil
        }
        return value
    }
}

internal struct ChatMeetingContactInvitation: Codable {
    private static let businessID = "demo.meeting.direct.call"
    private let businessID: String
    let roomID: String

    static func meetingID(for roomID: String) -> String? {
        let bytes = roomID.utf8
        guard bytes.count == 37, roomID.hasPrefix("chat_"),
              bytes.dropFirst(5).allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        let hex = Array(bytes.dropFirst(5))
        let groups = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32]
        return groups.map { String(decoding: hex[$0], as: UTF8.self) }.joined(separator: "-")
    }

    static func encode(roomID: String) -> String? {
        guard meetingID(for: roomID) != nil,
              let data = try? JSONEncoder().encode(Self(businessID: businessID, roomID: roomID)) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func matches(_ payload: String, roomID: String) -> Bool {
        guard payload.utf8.count <= 256, meetingID(for: roomID) != nil,
              let fields = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: String] else { return false }
        return fields == ["businessID": businessID, "roomID": roomID]
    }
}

internal struct ChatMeetingPushInvitation {
    let roomID: String
    let title: String
    let ownerName: String
    let memberCount: Int

    static func decode(_ ext: String) -> Self? {
        guard ext.utf8.count <= 4096,
              let payload = try? JSONSerialization.jsonObject(with: Data(ext.utf8)) as? [String: Any],
              payload["NotificationType"] as? String == "conference_invitation",
              let roomID = payload["RoomId"] as? String, roomID.utf8.count == 37,
              roomID.hasPrefix("chat_"),
              roomID.utf8.dropFirst(5).allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return Self(roomID: roomID, title: String((payload["RoomName"] as? String ?? "").prefix(512)),
                    ownerName: String((payload["OwnerName"] as? String ?? "").prefix(256)),
                    memberCount: max(0, payload["MemberCount"] as? Int ?? 0))
    }
}

internal func meetingText(_ key: String) -> String {
    LocalizedChatString("ChatMeeting" + key)
}

internal struct ChatMeetingPerson: Codable, Equatable {
    let id: String
    let name: String
    var avatar: String = ""

    private enum CodingKeys: String, CodingKey {
        case id, name
    }

    func displayName(fallback: String = "") -> String {
        [name, fallback, id]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? "?"
    }

    static func ordered(_ incoming: [Self], preserving previous: [Self]) -> [Self] {
        var latest: [String: Self] = [:]
        var incomingIDs: [String] = []
        for person in incoming where !person.id.isEmpty {
            if latest[person.id] == nil { incomingIDs.append(person.id) }
            latest[person.id] = person
        }
        var seen = Set<String>()
        let ids = previous.map(\.id) + incomingIDs
        return ids.compactMap { id in
            guard let person = latest[id], seen.insert(id).inserted else { return nil }
            return person
        }
    }
}

internal struct ChatMeetingGroupState: Codable, Equatable {
    static let attributeKey = "demo_meeting_states"
    static let legacyPreviewSize = 4
    static let maxRosterSize = 100
    static let writeByteLimit = 3 * 1024
    static let minimumWriteByteLimit = 512
    let version: Int
    let meetingID: String
    let roomID: String
    let participantCount: Int
    var participants: [ChatMeetingPerson]
    let ended: Bool
    let updatedAt: TimeInterval
    var additionalParticipantIDs: [String]? = nil

    private enum CodingKeys: String, CodingKey {
        case version, meetingID, roomID, participantCount, participants, ended, updatedAt, additionalParticipantIDs
    }

    init(version: Int, meetingID: String, roomID: String, participantCount: Int, participants: [ChatMeetingPerson],
         ended: Bool, updatedAt: TimeInterval, additionalParticipantIDs: [String]? = nil) {
        self.version = version
        self.meetingID = meetingID
        self.roomID = roomID
        self.participantCount = participantCount
        self.participants = participants
        self.ended = ended
        self.updatedAt = updatedAt
        self.additionalParticipantIDs = additionalParticipantIDs
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        meetingID = try values.decode(String.self, forKey: .meetingID)
        roomID = try values.decode(String.self, forKey: .roomID)
        participantCount = try values.decode(Int.self, forKey: .participantCount)
        participants = try values.decode([ChatMeetingPerson].self, forKey: .participants)
        ended = try values.decode(Bool.self, forKey: .ended)
        updatedAt = try values.decode(TimeInterval.self, forKey: .updatedAt)
        additionalParticipantIDs = try? values.decode([String].self, forKey: .additionalParticipantIDs)
    }

    var rosterParticipants: [ChatMeetingPerson] {
        guard !ended, let ids = additionalParticipantIDs,
              ids.count <= min(Self.maxRosterSize, participantCount) - participants.count,
              ids.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 256 }),
              Set(ids).count == ids.count,
              Set(participants.map(\.id)).isDisjoint(with: ids) else { return participants }
        return participants + ids.map { ChatMeetingPerson(id: $0, name: "") }
    }

    var isValid: Bool {
        guard version == 1, let uuid = UUID(uuidString: meetingID),
              roomID == "chat_" + uuid.uuidString.lowercased().replacingOccurrences(of: "-", with: ""),
              (0...100_000).contains(participantCount), ended || participantCount > 0,
              participants.count <= Self.legacyPreviewSize, updatedAt.isFinite, updatedAt >= 0 else { return false }
        return participants.allSatisfy { !$0.id.isEmpty && $0.id.utf8.count <= 256
            && $0.name.utf8.count <= 128 }
    }

    static func decodeStates(_ json: String?) -> [String: Self] {
        guard let json, json.utf8.count <= 4096, let data = json.data(using: .utf8),
              let states = try? JSONDecoder().decode([String: Self].self, from: data) else { return [:] }
        return states.filter { $0.key == $0.value.meetingID && $0.value.isValid }
    }

    static func encodeStates(_ states: [String: Self], keeping meetingID: String,
                             byteLimit: Int = Self.writeByteLimit) -> String? {
        var retained = states.filter { $0.key == $0.value.meetingID && $0.value.isValid }
        guard retained[meetingID] != nil else { return nil }
        while let data = try? JSONEncoder().encode(retained) {
            if data.count <= byteLimit { return String(data: data, encoding: .utf8) }
            guard let oldest = retained.values.filter({ $0.meetingID != meetingID })
                .min(by: { first, second in
                    if first.ended != second.ended { return first.ended }
                    if first.updatedAt != second.updatedAt { return first.updatedAt < second.updatedAt }
                    return first.meetingID < second.meetingID
                }) else {
                    guard var state = retained[meetingID] else { return nil }
                    if let ids = state.additionalParticipantIDs, !ids.isEmpty {
                        state.additionalParticipantIDs = ids.count == 1 ? nil : Array(ids.dropLast())
                    } else if !state.participants.isEmpty {
                        state.participants = []
                    } else { return nil }
                    retained[meetingID] = state
                    continue
                }
            retained.removeValue(forKey: oldest.meetingID)
        }
        return nil
    }
}

internal struct ChatMeetingSnapshot {
    enum Status {
        case starting, checking, running, ended, unavailable
    }

    var status: Status = .checking
    var participants: [ChatMeetingPerson] = []
    var participantCount: Int?
    var joined = false
    var busy = false

    var isRunning: Bool { status != .ended && (status == .running || joined) }

    func canOpenCard(invitationFailed: Bool) -> Bool {
        status != .ended && !busy && (isRunning || invitationFailed)
    }
}
