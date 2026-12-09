import AtomicXCore
import Combine
import Foundation
import ImSDK_Plus

struct EntryContact: Equatable {
    let userID: String
    let displayName: String
    let avatarURL: String?
    let isFriend: Bool

    var key: String { userID.lowercased() }
}

enum EntrySearchFeedback {
    case emptyQuery
    case selfUser
    case notRegistered
    case networkFailed
    case limit
    case partialUnregistered
}

enum EntryResultMode {
    case friends
    case friendResults
    case remoteID
}

enum EntryLoadState {
    case loading
    case failed
    case ready
}

final class EntryContactController {
    var onUpdate: (() -> Void)?
    var onFeedback: ((EntrySearchFeedback, String) -> Void)?
    var onQueryConsumed: (() -> Void)?

    let selection: CallEntrySelection
    private var friends: [EntryContact] = []
    private var remoteContact: EntryContact?
    private var knownContacts: [String: EntryContact] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var searchToken = 0
    private var loadToken = 0
    private var closed = false

    private(set) var submittedQuery = ""
    private(set) var resultMode: EntryResultMode = .friends
    private(set) var loadState: EntryLoadState = .loading

    var isFull: Bool { selection.userIDs.count >= CallEntryState.maxCalleeIDs }

    var visibleContacts: [EntryContact] {
        switch resultMode {
        case .friends:
            return orderedFriends()
        case .friendResults:
            return matchFriends(submittedQuery)
        case .remoteID:
            return remoteContact.map { [$0] } ?? []
        }
    }

    init(selection: CallEntrySelection) {
        self.selection = selection
    }

    func start() {
        guard cancellables.isEmpty else { return }
        ContactStore.shared.state.subscribe()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] contactState in
                guard let self else { return }
                self.friends = contactState.friendList.map { info in
                    let name = info.friendRemark?.isEmpty == false ? info.friendRemark!
                        : (info.nickname?.isEmpty == false ? info.nickname! : info.userID)
                    return EntryContact(userID: info.userID, displayName: name, avatarURL: info.avatarURL, isFriend: true)
                }
                self.friends.forEach { self.knownContacts[$0.key] = $0 }
                if !self.friends.isEmpty {
                    self.loadState = .ready
                }
                self.onUpdate?()
            }
            .store(in: &cancellables)
        loadFriends()
    }

    func reload() {
        guard !closed else { return }
        loadFriends()
    }

    func close() {
        closed = true
        searchToken += 1
        loadToken += 1
        cancellables.removeAll()
    }

    func submitSearch(_ rawQuery: String) {
        guard !isFull else { return }
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            clearSearch()
            onFeedback?(.emptyQuery, "")
            return
        }
        if isSelfQuery(query) {
            rejectSearch(.selfUser)
            return
        }
        if CallEntryState.containsSeparator(query) {
            addIDs(query)
            return
        }
        if !matchFriends(query).isEmpty {
            searchToken += 1
            remoteContact = nil
            submittedQuery = query
            resultMode = .friendResults
            onUpdate?()
            return
        }
        lookup([query]) { [weak self] profiles, failed in
            guard let self else { return }
            let profile = profiles.first
            if failed {
                self.onFeedback?(.networkFailed, "")
            } else if let profile {
                self.remoteContact = profile
                self.submittedQuery = query
                self.resultMode = .remoteID
                self.onUpdate?()
            } else {
                self.rejectSearch(.notRegistered)
            }
        }
    }

    func addIDs(_ raw: String) {
        if isSelfQuery(raw) {
            rejectSearch(.selfUser)
            return
        }
        let ids = CallEntryState.parseIDs(raw)
        guard !ids.isEmpty else { return }
        lookup(ids) { [weak self] profiles, failed in
            guard let self else { return }
            if failed {
                self.onFeedback?(.networkFailed, "")
                return
            }
            let registered = Dictionary(profiles.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            let hits = ids.compactMap { registered[$0.lowercased()] }
            let missing = ids.filter { registered[$0.lowercased()] == nil }
            if !hits.isEmpty, !self.appendContacts(hits) {
                return
            }
            if !missing.isEmpty {
                self.onFeedback?(.partialUnregistered, missing.joined(separator: "、"))
            }
            self.consumeQuery()
        }
    }

    func toggle(_ contact: EntryContact) {
        if isSelected(contact.userID) {
            remove(contact.userID)
            return
        }
        guard appendContacts([contact]) else { return }
        if resultMode != .friends {
            consumeQuery()
        }
    }

    func addRemote(_ contact: EntryContact) {
        guard !isSelected(contact.userID) else { return }
        if appendContacts([contact]) {
            consumeQuery()
        }
    }

    func remove(_ userID: String) {
        selection.userIDs.removeAll { $0.caseInsensitiveCompare(userID) == .orderedSame }
        onUpdate?()
    }

    func clearSelection() {
        selection.userIDs.removeAll()
        onUpdate?()
    }

    func clearSearch() {
        searchToken += 1
        submittedQuery = ""
        remoteContact = nil
        resultMode = .friends
        onUpdate?()
    }

    func isSelected(_ userID: String) -> Bool {
        selection.userIDs.contains { $0.caseInsensitiveCompare(userID) == .orderedSame }
    }

    func isSelf(_ userID: String) -> Bool {
        guard let selfID = LoginStore.shared.state.value.loginUserInfo?.userID else { return false }
        return selfID.caseInsensitiveCompare(userID) == .orderedSame
    }

    func contactFor(_ userID: String) -> EntryContact {
        knownContacts[userID.lowercased()]
            ?? EntryContact(userID: userID, displayName: userID, avatarURL: nil, isFriend: false)
    }

    private func loadFriends() {
        loadToken += 1
        let token = loadToken
        loadState = .loading
        onUpdate?()
        ContactStore.shared.loadFriends { [weak self] result in
            DispatchQueue.main.async {
                guard let self, !self.closed, token == self.loadToken else { return }
                if case .failure = result {
                    self.loadState = .failed
                } else {
                    self.loadState = .ready
                }
                self.onUpdate?()
            }
        }
    }

    private func lookup(_ ids: [String], completion: @escaping ([EntryContact], Bool) -> Void) {
        searchToken += 1
        let token = searchToken
        V2TIMManager.sharedInstance().getUsersInfo(ids, succ: { [weak self] profiles in
            self?.deliver(token: token) {
                let contacts = (profiles ?? []).compactMap { self?.contact(from: $0) }
                completion(contacts, false)
            }
        }, fail: { [weak self] code, _ in
            if code == 70107 {
                self?.deliver(token: token) { completion([], false) }
            } else {
                self?.deliver(token: token) { completion([], true) }
            }
        })
    }

    private func deliver(token: Int, block: @escaping () -> Void) {
        DispatchQueue.main.async {
            guard !self.closed, token == self.searchToken else { return }
            block()
            self.onUpdate?()
        }
    }

    private func appendContacts(_ contacts: [EntryContact]) -> Bool {
        if contacts.contains(where: { isSelf($0.userID) }) {
            onFeedback?(.selfUser, "")
            return false
        }
        var next = selection.userIDs
        for contact in contacts {
            if knownContacts[contact.key]?.isFriend != true {
                knownContacts[contact.key] = contact
            }
            if !next.contains(where: { $0.caseInsensitiveCompare(contact.userID) == .orderedSame }) {
                next.append(contact.userID)
            }
        }
        guard next.count <= CallEntryState.maxCalleeIDs else {
            onFeedback?(.limit, "")
            return false
        }
        selection.userIDs = next
        onUpdate?()
        return true
    }

    private func rejectSearch(_ feedback: EntrySearchFeedback) {
        clearSearch()
        onFeedback?(feedback, "")
    }

    private func consumeQuery() {
        clearSearch()
        onQueryConsumed?()
    }

    private func orderedFriends() -> [EntryContact] {
        var rank: [String: Int] = [:]
        for (index, id) in selection.userIDs.enumerated() where rank[id.lowercased()] == nil {
            rank[id.lowercased()] = index
        }
        var head: [(Int, EntryContact)] = []
        var rest: [EntryContact] = []
        for contact in friends {
            if let at = rank[contact.key] {
                head.append((at, contact))
            } else {
                rest.append(contact)
            }
        }
        head.sort { $0.0 < $1.0 }
        return head.map(\.1) + rest
    }

    private func matchFriends(_ query: String) -> [EntryContact] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return [] }
        return friends.filter { $0.key.contains(key) || $0.displayName.lowercased().contains(key) }
    }

    private func isSelfQuery(_ raw: String) -> Bool {
        let info = LoginStore.shared.state.value.loginUserInfo
        let keys = [info?.userID, info?.nickname]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard !keys.isEmpty else { return false }
        return CallEntryState.parseIDs(raw).contains { keys.contains($0.lowercased()) }
    }

    private func contact(from profile: V2TIMUserFullInfo) -> EntryContact? {
        guard let userID = profile.userID, !userID.isEmpty else { return nil }
        if let existing = knownContacts[userID.lowercased()], existing.isFriend {
            return existing
        }
        let name = profile.nickName?.isEmpty == false ? profile.nickName! : userID
        return EntryContact(userID: userID, displayName: name, avatarURL: profile.faceURL, isFriend: false)
    }
}
