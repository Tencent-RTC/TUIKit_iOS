import Foundation
import Combine
import AtomicXCore

final class MessageListViewModel {
    private static let groupIDPrefixLength = 6

    private static let locateMessagePageCount = 10

    private static let initialLoadPageCount = 20

    private static let latestLoadPageCount = 20

    private static let aroundMessagePageCount = 20

    private static let timeGroupingInterval: TimeInterval = 300

    private static let maxSyncRepairAttempts = 3

    private static let syncRepairSettleSeconds: TimeInterval = 0.6

    private static let syncRepairWindowSeconds: TimeInterval = 30

    private static let syncRepairHoldTimeoutSeconds: TimeInterval = 5

    private static let reactionCountLimitCode = 23005

    private static let reactionUserCountLimitCode = 23006

    private static let reactionUsersPageSize = 100

    private static let maxReactionUserPages = 5

    let conversationID: String

    let config: ChatMessageListConfig

    let locateMessage: MessageInfo?

    /// 机器人会话控制器（仅 @RBT# 会话非空），驱动「正在输入」占位气泡与回复状态跟踪。
    let chatbotController: ChatbotConversationController?

    @Published private(set) var messageList: [MessageInfo] = []

    @Published private(set) var hasMoreOlderMessage: Bool = false

    @Published private(set) var hasMoreNewerMessage: Bool = false

    @Published private(set) var isMultiSelectMode: Bool = false

    @Published private(set) var selectedMessageIDs: Set<String> = []

    @Published private(set) var processingAuxiliaryTextIDs: Set<String> = []

    @Published private(set) var hiddenAuxiliaryTextIDs: Set<String> = []

    @Published private(set) var translationAtUserNamesVersion: Int = 0

    var messageEventPublisher: AnyPublisher<MessageEvent, Never> {
        store.messageEventPublisher
            .filter { [weak self] event in
                // 遮挡期间列表里看不到这条消息，放行会让滚动定位指向不存在的目标
                guard let self = self else { return true }
                if case .onReceiveNewMessage = event {
                    return !self.holdingDirtyMessageList
                }
                return true
            }
            .eraseToAnyPublisher()
    }

    var messageListStore: MessageListStore { store }

    var currentUserID: String? {
        let uid = LoginStore.shared.state.value.loginUserInfo?.userID
        return (uid?.isEmpty == false) ? uid : nil
    }

    var isGroupChat: Bool { conversationID.hasPrefix("group_") }

    var groupID: String { isGroupChat ? String(conversationID.dropFirst(Self.groupIDPrefixLength)) : conversationID }

    private let store: MessageListStore

    private let conversationStore: ConversationListStore

    private var cancellables = Set<AnyCancellable>()

    private var storeMessages: [MessageInfo] = []

    private var processingMessages: [MessageInfo] = []

    private var lastVisiblePlaceholderSignatures: [String] = []

    private var chatbotPlaceholderDeferred = false

    private var streamingGrowthObserver: NSObjectProtocol?

    private var translationAtUserNamesByMessageID: [String: [String]] = [:]

    private var resolvingTranslationAtUserNameMessageIDs: Set<String> = []

    private var reactionUsersBySnapshotKey: [String: [UserProfile]] = [:]

    private var loadingReactionUserSnapshotKeys: Set<String> = []

    private let reactionUsersUpdatedSubject = PassthroughSubject<String, Never>()

    var reactionUsersUpdatedPublisher: AnyPublisher<String, Never> {
        reactionUsersUpdatedSubject.eraseToAnyPublisher()
    }

    // MARK: - 登录同步污染修复

    /// 正在遮挡被登录同步污染的列表，此间到达的消息不会出现在 messageList 里。
    private var holdingDirtyMessageList = false

    private let syncRepairPolicy = MessageListSyncRepairPolicy()

    private let createdAtUptime = ProcessInfo.processInfo.systemUptime

    private var syncRepairHoldReleased = false

    private var lastCleanMessages: [MessageInfo] = []

    private var syncRepairAttempts = 0

    private var syncRepairWorkItem: DispatchWorkItem?

    private var syncRepairHoldTimeoutWorkItem: DispatchWorkItem?

    // MARK: - Init

    init(conversationID: String,
         config: ChatMessageListConfig = ChatMessageListConfig(),
         locateMessage: MessageInfo? = nil,
         chatbotController: ChatbotConversationController? = nil,
         conversationStore: ConversationListStore = ConversationListStore.create()) {
        self.conversationID = conversationID
        self.config = config
        self.locateMessage = locateMessage
        self.chatbotController = chatbotController
        self.conversationStore = conversationStore
        self.store = MessageListStore.create(conversationID: conversationID)
        subscribeState()
        streamingGrowthObserver = NotificationCenter.default.addObserver(
            forName: .messageListStreamingContentDidGrow,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.chatbotPlaceholderDeferred else { return }
            guard !self.isLastInboundMessageRevealing(self.storeMessages) else { return }
            self.mergeMessageList()
        }
    }

    deinit {
        if let streamingGrowthObserver {
            NotificationCenter.default.removeObserver(streamingGrowthObserver)
        }
    }

    // MARK: - Load (分页拉取，对齐声明式 fetchMessages / loadMoreOlder / loadMoreNewer)

    func fetchInitialMessages(completion: (() -> Void)? = nil) {
        guard let locate = locateMessage, !locate.msgID.isEmpty else {
            loadInitialMessageWindow(cursor: nil) { completion?() }
            return
        }
        loadInitialMessageWindow(cursor: locate) { [weak self] in
            guard let self, !self.containsLoadedMessage(locate.msgID) else { completion?(); return }
            guard let cursor = self.historyMetadataCursor(for: locate) else {
                self.loadInitialMessageWindow(cursor: nil) { completion?() }
                return
            }
            self.loadInitialMessageWindow(cursor: cursor, pageCount: Self.aroundMessagePageCount) { [weak self] in
                guard let self, !self.containsLoadedMessage(locate.msgID) else { completion?(); return }
                self.loadInitialMessageWindow(cursor: nil) { completion?() }
            }
        }
    }

    private func loadInitialMessageWindow(cursor: MessageInfo?, pageCount: Int? = nil, completion: @escaping () -> Void) {
        var option = MessageLoadOption()
        option.cursor = cursor
        option.direction = cursor == nil ? .older : .both
        option.pageCount = pageCount ?? (cursor == nil ? Self.initialLoadPageCount : Self.locateMessagePageCount)
        store.loadMessages(option: option) { [weak self] result in
            DispatchQueue.main.async {
                self?.logIfFailed(result, action: "fetchInitialMessages")
                completion()
            }
        }
    }

    private func containsLoadedMessage(_ msgID: String) -> Bool {
        store.state.value.messageList.contains { $0.msgID == msgID }
    }

    private func historyMetadataCursor(for target: MessageInfo) -> MessageInfo? {
        var cursor = MessageInfo()
        cursor.msgID = target.msgID
        if isGroupChat, let sequence = target.sequence, sequence > 0 {
            cursor.sequence = sequence
        } else if let timestamp = target.timestamp, timestamp > 0 {
            cursor.timestamp = timestamp
        } else {
            return nil
        }
        return cursor
    }

    func loadOlderMessages(completion: (() -> Void)? = nil) {
        store.loadOlderMessages { [weak self] result in
            DispatchQueue.main.async {
                self?.logIfFailed(result, action: "loadOlderMessages")
                completion?()
            }
        }
    }

    func loadNewerMessages(completion: (() -> Void)? = nil) {
        store.loadNewerMessages { [weak self] result in
            DispatchQueue.main.async {
                self?.logIfFailed(result, action: "loadNewerMessages")
                completion?()
            }
        }
    }

    func reloadLatestMessages(completion: ((Bool) -> Void)? = nil) {
        var option = MessageLoadOption()
        option.direction = .older
        option.pageCount = Self.latestLoadPageCount
        store.loadMessages(option: option) { [weak self] result in
            DispatchQueue.main.async {
                self?.logIfFailed(result, action: "reloadLatestMessages")
                if case .success = result {
                    completion?(true)
                } else {
                    completion?(false)
                }
            }
        }
    }

    func loadMessagesAroundMessage(_ message: MessageInfo, completion: (() -> Void)? = nil) {
        guard !message.msgID.isEmpty || (message.sequence ?? 0) > 0 else { completion?(); return }
        var option = MessageLoadOption()
        option.cursor = message
        option.direction = .both
        option.pageCount = Self.aroundMessagePageCount
        store.loadMessages(option: option) { [weak self] result in
            DispatchQueue.main.async {
                self?.logIfFailed(result, action: "loadMessagesAroundMessage")
                completion?()
            }
        }
    }

    func loadOlderMessagesUntilSequence(_ sequence: Int64,
                                        maxLoadCount: Int,
                                        completion: (() -> Void)? = nil) {
        if messageList.contains(where: { $0.sequence == sequence }) || maxLoadCount <= 0 || !hasMoreOlderMessage {
            completion?()
            return
        }
        loadOlderMessages { [weak self] in
            guard let self = self else { completion?(); return }
            self.loadOlderMessagesUntilSequence(sequence, maxLoadCount: maxLoadCount - 1, completion: completion)
        }
    }

    func fetchGroupAtInfoList(completion: @escaping ([GroupAtInfo]) -> Void) {
        guard isGroupChat else { completion([]); return }
        let handler = GroupAtInfoFetchHandler { atInfoList in
            DispatchQueue.main.async { completion(atInfoList) }
        }
        conversationStore.getConversationInfo(conversationID: conversationID, completion: handler)
    }

    func isQuotedOriginalUnreachable(_ quoteInfo: MessageQuoteInfo) -> Bool {
        return quoteInfo.status == .deleted || quoteInfo.status == .revoked
    }

    // MARK: - Reaction (乐观更新：先本地插入/移除 chip，失败回滚，server 推送后以服务端数据为准)

    func toggleReaction(message: MessageInfo, reactionID: String) {
        guard !reactionID.isEmpty, !message.msgID.isEmpty else { return }
        guard let index = messageList.firstIndex(where: { $0.msgID == message.msgID }) else { return }
        let current = messageList[index]
        let isAdd = !(current.reactionList.first(where: { $0.reactionID == reactionID })?.reactedByMyself ?? false)

        let snapshot = current.reactionList
        var optimistic = current
        optimistic.reactionList = makeOptimisticReactionList(from: current.reactionList, reactionID: reactionID, add: isAdd)
        messageList[index] = optimistic

        let actionStore = MessageActionStore.create(message: current)
        let completion: (Result<Void, ErrorInfo>) -> Void = { [weak self] result in
            guard let self = self else { return }
            if case .failure(let error) = result {
                DispatchQueue.main.async {
                    if let idx = self.messageList.firstIndex(where: { $0.msgID == message.msgID }) {
                        self.messageList[idx].reactionList = snapshot
                    }
                    if isAdd {
                        WindowToastManager.shared.warning(Self.addReactionFailureText(code: Int(error.code)))
                    }
                }
            }
        }
        if isAdd {
            actionStore.addReaction(reactionID: reactionID, completion: completion)
        } else {
            actionStore.removeReaction(reactionID: reactionID, completion: completion)
        }
    }

    static func needsFullReactionUserFetch(_ reaction: MessageReaction) -> Bool {
        return !reaction.reactionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && reaction.totalUserCount > reaction.partialUserList.count
    }

    static func reactionSnapshotKey(msgID: String, reaction: MessageReaction) -> String {
        let partialIDs = reaction.partialUserList.map(\.userID).joined(separator: ",")
        return "\(msgID)|\(reaction.reactionID)|\(reaction.totalUserCount)|\(reaction.reactedByMyself)|\(partialIDs)"
    }

    private static func reactionKeyPrefix(msgID: String, reactionID: String) -> String {
        return "\(msgID)|\(reactionID)|"
    }

    func resolveReactionUsers(message: MessageInfo, reaction: MessageReaction) -> [UserProfile] {
        guard Self.needsFullReactionUserFetch(reaction) else {
            return reaction.partialUserList
        }
        let msgID = message.msgID
        guard !msgID.isEmpty else {
            return reaction.partialUserList
        }
        let snapshotKey = Self.reactionSnapshotKey(msgID: msgID, reaction: reaction)
        if let cached = reactionUsersBySnapshotKey[snapshotKey] {
            return cached
        }
        requestAllReactionUsers(
            message: message,
            msgID: msgID,
            reactionID: reaction.reactionID,
            snapshotKey: snapshotKey
        )
        return reaction.partialUserList
    }

    private func requestAllReactionUsers(
        message: MessageInfo,
        msgID: String,
        reactionID: String,
        snapshotKey: String
    ) {
        guard loadingReactionUserSnapshotKeys.insert(snapshotKey).inserted else {
            return
        }
        let actionStore = MessageActionStore.create(message: message)
        actionStore.loadReactionUsers(reactionID: reactionID, count: Self.reactionUsersPageSize) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success:
                    self.loadRemainingReactionUsers(
                        actionStore: actionStore,
                        msgID: msgID,
                        reactionID: reactionID,
                        snapshotKey: snapshotKey,
                        page: 1
                    )
                case .failure:
                    self.loadingReactionUserSnapshotKeys.remove(snapshotKey)
                }
            }
        }
    }

    private func loadRemainingReactionUsers(
        actionStore: MessageActionStore,
        msgID: String,
        reactionID: String,
        snapshotKey: String,
        page: Int
    ) {
        if actionStore.state.value.hasMoreReactionUsers && page < Self.maxReactionUserPages {
            actionStore.loadMoreReactionUsers { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    switch result {
                    case .success:
                        self.loadRemainingReactionUsers(
                            actionStore: actionStore,
                            msgID: msgID,
                            reactionID: reactionID,
                            snapshotKey: snapshotKey,
                            page: page + 1
                        )
                    case .failure:
                        self.finishReactionUsersLoad(
                            msgID: msgID,
                            reactionID: reactionID,
                            snapshotKey: snapshotKey,
                            users: actionStore.state.value.reactionUserList
                        )
                    }
                }
            }
        } else {
            finishReactionUsersLoad(
                msgID: msgID,
                reactionID: reactionID,
                snapshotKey: snapshotKey,
                users: actionStore.state.value.reactionUserList
            )
        }
    }

    private func finishReactionUsersLoad(
        msgID: String,
        reactionID: String,
        snapshotKey: String,
        users: [UserProfile]
    ) {
        loadingReactionUserSnapshotKeys.remove(snapshotKey)
        guard !users.isEmpty else { return }
        let prefix = Self.reactionKeyPrefix(msgID: msgID, reactionID: reactionID)
        reactionUsersBySnapshotKey = reactionUsersBySnapshotKey.filter { !$0.key.hasPrefix(prefix) }
        reactionUsersBySnapshotKey[snapshotKey] = users
        reactionUsersUpdatedSubject.send(msgID)
    }

    // MARK: - Delete / Forward / Read Receipt (转发给核心 store)

    func deleteMessages(_ messages: [MessageInfo], completion: (() -> Void)? = nil) {
        guard !messages.isEmpty else { completion?(); return }
        store.deleteMessages(messageList: messages) { [weak self] result in
            DispatchQueue.main.async {
                self?.logIfFailed(result, action: "deleteMessages")
                if case .success = result { completion?() }
            }
        }
    }

    func forwardMessages(_ messages: [MessageInfo],
                         option: ForwardMessageOption,
                         toConversationID targetConversationID: String,
                         completion: @escaping (Bool) -> Void) {
        store.forwardMessages(messageList: messages, option: option, conversationID: targetConversationID) { [weak self] result in
            DispatchQueue.main.async {
                self?.logIfFailed(result, action: "forwardMessages")
                if case .success = result { completion(true) } else { completion(false) }
            }
        }
    }

    func makeMergedForwardInfo(messages: [MessageInfo]) -> MergedForwardInfo {
        var info = MergedForwardInfo()
        info.title = MessageDisplayHelper.generateMergedTitle(messages: messages, conversationID: conversationID)
        info.abstractList = MessageDisplayHelper.generateAbstractList(messages: messages)
        info.compatibleText = "Merged messages"
        return info
    }

    func syncConversationAsRead() {
        clearConversationUnreadCount()
        conversationStore.markConversation(
            conversationIDList: [conversationID],
            markType: .unread,
            enable: false,
            completion: nil
        )
    }

    func clearConversationUnreadCount() {
        conversationStore.clearConversationUnreadCount(conversationID: conversationID, completion: nil)
    }

    func sendReadReceipts(for messages: [MessageInfo]) {
        let receiptMessages = messages.filter { !$0.isSentBySelf && $0.needReadReceipt }
        guard !receiptMessages.isEmpty else { return }
        store.sendMessageReadReceipts(messageList: receiptMessages, completion: nil)
    }

    func resendMessage(_ message: MessageInfo) {
        guard let payload = Self.sendPayload(from: message) else { return }
        var option = SendMessageOption()
        option.needReadReceipt = message.needReadReceipt
        option.atUserList = message.atUserList.isEmpty ? nil : message.atUserList
        option.isExtensionEnabled = message.isExtensionEnabled
        option.offlinePushInfo = message.offlinePushInfo
        store.deleteMessages(messageList: [message]) { _ in }
        let inputStore = MessageInputStore.create(conversationID: conversationID)
        inputStore.sendMessage(payload: payload, option: option) { [weak self] result in
            DispatchQueue.main.async {
                self?.logIfFailed(result, action: "resendMessage")
            }
        }
    }

    // MARK: - Multi-Select (对齐声明式 MultiSelectManager)

    private(set) var multiSelectAnchorMessageID: String?

    func enterMultiSelectMode(initialMessageID: String?) {
        if let id = initialMessageID, !id.isEmpty {
            selectedMessageIDs.insert(id)
            multiSelectAnchorMessageID = id
        }
        isMultiSelectMode = true
    }

    func exitMultiSelectMode() {
        isMultiSelectMode = false
        selectedMessageIDs.removeAll()
        multiSelectAnchorMessageID = nil
    }

    func toggleSelection(_ message: MessageInfo) {
        let msgID = message.msgID
        guard !msgID.isEmpty else { return }
        if selectedMessageIDs.contains(msgID) {
            selectedMessageIDs.remove(msgID)
        } else {
            selectedMessageIDs.insert(msgID)
        }
    }

    func isSelected(_ message: MessageInfo) -> Bool {
        return !message.msgID.isEmpty && selectedMessageIDs.contains(message.msgID)
    }

    func getSelectedMessages() -> [MessageInfo] {
        return messageList.filter { !$0.msgID.isEmpty && selectedMessageIDs.contains($0.msgID) }
    }

    // MARK: - Auxiliary Text (语音转文字 / 翻译，对齐 Android MessageListViewModel)

    func convertVoiceToText(_ message: MessageInfo) {
        let msgID = message.msgID
        guard !msgID.isEmpty else { return }
        guard !processingAuxiliaryTextIDs.contains(msgID) else { return }
        hiddenAuxiliaryTextIDs.remove(msgID)
        processingAuxiliaryTextIDs.insert(msgID)
        let actionStore = MessageActionStore.create(message: message)
        actionStore.convertVoiceToText(language: "") { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.processingAuxiliaryTextIDs.remove(msgID)
                if case .failure = result {
                    WindowToastManager.shared.error(LocalizedChatString("ConvertToTextFailed"))
                }
            }
        }
    }

    func translateTextMessage(_ message: MessageInfo) {
        let msgID = message.msgID
        guard !msgID.isEmpty else { return }
        guard !processingAuxiliaryTextIDs.contains(msgID) else { return }
        guard case .text(let payload) = message.messagePayload else { return }
        let originalText = payload.text
        guard !originalText.isEmpty else { return }
        let targetLanguage = AppBuilderConfig.shared.translateTargetLanguage.isEmpty
            ? "en" : AppBuilderConfig.shared.translateTargetLanguage
        if let translatedText = payload.translatedText,
           !translatedText.isEmpty,
           payload.translateLanguage == targetLanguage || translatedText[targetLanguage] != nil {
            hiddenAuxiliaryTextIDs.remove(msgID)
            return
        }
        hiddenAuxiliaryTextIDs.remove(msgID)
        processingAuxiliaryTextIDs.insert(msgID)
        resolveAndCacheTranslationAtUserNames(for: message) { [weak self] atUserNames in
            guard let self = self else { return }
            let splitResult = TranslationTextParser.splitTextByEmojiAndAtUsers(
                originalText,
                atUserNames: atUserNames
            )
            let textArray = splitResult?.text ?? []
            guard !textArray.isEmpty else {
                self.processingAuxiliaryTextIDs.remove(msgID)
                return
            }
            let actionStore = MessageActionStore.create(message: message)
            actionStore.translateText(
                sourceTextList: textArray,
                sourceLanguage: nil,
                targetLanguage: targetLanguage
            ) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.processingAuxiliaryTextIDs.remove(msgID)
                    if case .failure = result {
                        WindowToastManager.shared.error(LocalizedChatString("TranslateFailed"))
                    }
                }
            }
        }
    }

    func auxiliaryTextState(for message: MessageInfo) -> AuxiliaryTextDisplayState {
        let msgID = message.msgID
        guard !msgID.isEmpty else { return .hidden }
        if hiddenAuxiliaryTextIDs.contains(msgID) { return .hidden }
        let isProcessing = processingAuxiliaryTextIDs.contains(msgID)
        if isProcessing { return .loading }
        switch message.messagePayload {
        case .audio(let payload):
            if let asrText = payload.asrText, !asrText.isEmpty {
                return .text(content: asrText, footer: nil)
            }
        case .text(let payload):
            if let displayText = translatedDisplayText(for: message, payload: payload), !displayText.isEmpty {
                return .text(content: displayText, footer: LocalizedChatString("TranslateDefaultTips"))
            }
        default:
            break
        }
        return .hidden
    }

    private func translatedDisplayText(for message: MessageInfo, payload: TextMessagePayload) -> String? {
        guard let translatedText = payload.translatedText, !translatedText.isEmpty else { return nil }
        let originalText = payload.text
        guard !originalText.isEmpty else { return nil }

        let atUserNames = translationAtUserNamesByMessageID[message.msgID]
        if !message.atUserList.isEmpty && atUserNames == nil {
            ensureTranslationAtUserNames(for: message)
            return nil
        }

        if let splitResult = TranslationTextParser.splitTextByEmojiAndAtUsers(
            originalText,
            atUserNames: atUserNames
        ) {
            let hasMatchedSegment = splitResult.textIndex.contains { index in
                index >= 0 && index < splitResult.result.count && translatedText[splitResult.result[index]] != nil
            }
            if hasMatchedSegment {
                return TranslationTextParser.replacedStringWithArray(
                    splitResult.result,
                    indexArray: splitResult.textIndex,
                    replaceMap: translatedText
                )
            }
        }

        let targetLanguage = AppBuilderConfig.shared.translateTargetLanguage.isEmpty
            ? "en" : AppBuilderConfig.shared.translateTargetLanguage
        return translatedText[originalText] ?? translatedText[targetLanguage] ?? translatedText.values.first
    }

    private func ensureTranslationAtUserNames(for message: MessageInfo) {
        let msgID = message.msgID
        guard !msgID.isEmpty,
              !message.atUserList.isEmpty,
              translationAtUserNamesByMessageID[msgID] == nil,
              !resolvingTranslationAtUserNameMessageIDs.contains(msgID) else {
            return
        }
        resolvingTranslationAtUserNameMessageIDs.insert(msgID)
        resolveAtUserNames(for: message) { [weak self] atUserNames in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.resolvingTranslationAtUserNameMessageIDs.remove(msgID)
                self.translationAtUserNamesByMessageID[msgID] = atUserNames
                self.translationAtUserNamesVersion += 1
            }
        }
    }

    private func resolveAndCacheTranslationAtUserNames(
        for message: MessageInfo,
        completion: @escaping ([String]?) -> Void
    ) {
        let msgID = message.msgID
        if message.atUserList.isEmpty {
            completion(nil)
            return
        }
        if !msgID.isEmpty, let cached = translationAtUserNamesByMessageID[msgID] {
            completion(cached)
            return
        }
        resolveAtUserNames(for: message) { [weak self] atUserNames in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !msgID.isEmpty {
                    self.translationAtUserNamesByMessageID[msgID] = atUserNames
                    self.translationAtUserNamesVersion += 1
                }
                completion(atUserNames)
            }
        }
    }

    private func resolveAtUserNames(for message: MessageInfo, completion: @escaping ([String]) -> Void) {
        let atUserList = message.atUserList
        guard !atUserList.isEmpty else {
            completion([])
            return
        }
        let allMembersText = LocalizedChatString("MentionAll")
        var seenUserIDs = Set<String>()
        var regularUserIDs: [String] = []
        for userID in atUserList where userID != MentionInfo.atAllUserID {
            if seenUserIDs.insert(userID).inserted {
                regularUserIDs.append(userID)
            }
        }
        if regularUserIDs.isEmpty {
            completion(TranslationTextParser.atUserNames(
                atUserList: atUserList,
                displayNamesByUserID: [:],
                allMembersText: allMembersText
            ))
            return
        }
        ContactStore.shared.getContactInfo(
            userIDList: regularUserIDs,
            completion: TranslationAtUserLookupHandler(
                onSuccess: { contacts in
                    var displayNamesByUserID: [String: String] = [:]
                    for contact in contacts {
                        displayNamesByUserID[contact.userID] = ContactDisplayNameFormatter.name(for: contact)
                    }
                    completion(TranslationTextParser.atUserNames(
                        atUserList: atUserList,
                        displayNamesByUserID: displayNamesByUserID,
                        allMembersText: allMembersText
                    ))
                },
                onFailure: { _, _ in
                    completion(TranslationTextParser.atUserNames(
                        atUserList: atUserList,
                        displayNamesByUserID: [:],
                        allMembersText: allMembersText
                    ))
                }
            )
        )
    }

    // MARK: - Time Grouping (对齐声明式 getMessageTimeString：300s 聚合窗口)

    func messageTimeString(at index: Int, in displayedMessages: [MessageInfo]) -> String? {
        guard index >= 0, index < displayedMessages.count else { return nil }
        let message = displayedMessages[index]
        guard let messageDate = Self.date(from: message.timestamp) else { return nil }
        if index == 0 {
            return DateHelper.convertDateToMessageTimeStr(messageDate)
        }
        let previous = displayedMessages[index - 1]
        guard let previousDate = Self.date(from: previous.timestamp) else { return nil }
        if messageDate.timeIntervalSince(previousDate) > Self.timeGroupingInterval {
            return DateHelper.convertDateToMessageTimeStr(messageDate)
        }
        return nil
    }

    // MARK: - Private Helpers

    private func subscribeState() {
        store.state
            .subscribe(StatePublisherSelector(keyPath: \MessageListState.messageList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] list in
                guard let self = self else { return }
                self.scheduleSyncRepairIfNeeded(list)
                self.chatbotController?.onMessagesChanged(list)
                self.storeMessages = list
                self.mergeMessageList()
            }
            .store(in: &cancellables)

        chatbotController?.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.mergeMessageList()
            }
            .store(in: &cancellables)

        MessageListPlaceholderStore.shared.placeholdersByConversation
            .receive(on: DispatchQueue.main)
            .sink { [weak self] placeholdersByConversation in
                guard let self = self else { return }
                self.processingMessages = placeholdersByConversation[self.conversationID] ?? []

                guard self.visiblePlaceholderSignatures() != self.lastVisiblePlaceholderSignatures else { return }
                self.mergeMessageList()
            }
            .store(in: &cancellables)

        store.state
            .subscribe(StatePublisherSelector(keyPath: \MessageListState.hasOlderMessages))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.hasMoreOlderMessage = value }
            .store(in: &cancellables)

        store.state
            .subscribe(StatePublisherSelector(keyPath: \MessageListState.hasNewerMessages))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.hasMoreNewerMessage = value }
            .store(in: &cancellables)
    }

    private func mergeMessageList() {
        // 被登录同步污染期间不把脏数据放出去，继续吐上一份干净快照，
        // 避免界面先闪一批加载中的气泡再被重拉刷新
        let corrupted = !syncRepairHoldReleased && syncRepairPolicy.isCorrupted(storeMessages)
        holdingDirtyMessageList = corrupted
        let baseMessages: [MessageInfo]
        if corrupted {
            baseMessages = lastCleanMessages
        } else {
            lastCleanMessages = storeMessages
            baseMessages = storeMessages
        }

        let visiblePlaceholders = self.visiblePlaceholders(from: baseMessages)
        lastVisiblePlaceholderSignatures = visiblePlaceholders.map { placeholderSignature($0) }

        var merged = baseMessages
        if !visiblePlaceholders.isEmpty {
            merged += visiblePlaceholders
        }

        // 等待机器人回复期间，在列表最新端补一条「AI 正在输入」气泡。
        // 这条消息只存在于展示列表：不进本地库、不参与登录同步。
        let chatbotPlaceholderTimestamp = config._enableChatbotReplyPlaceholder
            ? chatbotController?.placeholderTimestampSeconds(baseMessages) : nil
        chatbotPlaceholderDeferred = chatbotPlaceholderTimestamp != nil && isLastInboundMessageRevealing(baseMessages)
        if let controller = chatbotController,
           let timestampSeconds = chatbotPlaceholderTimestamp,
           !chatbotPlaceholderDeferred {
            merged.append(ChatbotPlaceholderMessageFactory.create(
                conversationID: controller.conversationID,
                timestampSeconds: timestampSeconds,
                sender: ChatbotPlaceholderMessageFactory.resolveSender(baseMessages)
            ))
        }

        messageList = merged
    }

    private func isLastInboundMessageRevealing(_ messages: [MessageInfo]) -> Bool {
        guard let message = messages.last(where: { !$0.isSentBySelf && !$0.msgID.isEmpty }) else { return false }
        return StreamingMarkdownView.isRevealing(msgID: message.msgID)
    }

    private func visiblePlaceholders(from baseMessages: [MessageInfo]? = nil) -> [MessageInfo] {
        guard !processingMessages.isEmpty else { return [] }
        let sentMediaPaths = Set((baseMessages ?? storeMessages).compactMap { MessageListPlaceholderStore.localMediaPath(of: $0) })
        guard !sentMediaPaths.isEmpty else { return processingMessages }
        return processingMessages.filter { placeholder in
            guard let mediaPath = MessageListPlaceholderStore.localMediaPath(of: placeholder) else { return true }
            return !sentMediaPaths.contains(mediaPath)
        }
    }

    // MARK: - 登录同步污染修复（对齐 Android MessageListViewModel.scheduleSyncRepairIfNeeded）

    /// 登录同步会把历史消息经由新消息通道重放，污染列表顺序并让流式消息卡在加载态。
    /// 命中污染特征后等列表不再变化，再用历史接口重拉首屏覆盖掉。
    ///
    /// 每次列表变动都会重置延时，所以重拉一定发生在重放结束之后，不依赖同步完成回调的时机。
    private func scheduleSyncRepairIfNeeded(_ messages: [MessageInfo]) {
        if syncRepairHoldReleased { return }
        guard syncRepairPolicy.isCorrupted(messages) else { return }

        let exhausted = syncRepairAttempts >= Self.maxSyncRepairAttempts ||
            ProcessInfo.processInfo.systemUptime - createdAtUptime > Self.syncRepairWindowSeconds
        if exhausted {
            releaseSyncRepairHold()
            return
        }

        startSyncRepairHoldTimeout()
        syncRepairWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.syncRepairAttempts += 1
            self.reloadLatestMessages()
        }
        syncRepairWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.syncRepairSettleSeconds, execute: workItem)
    }

    /// 兜底：无论修复结果如何，都不允许长时间遮着不放。
    private func startSyncRepairHoldTimeout() {
        guard syncRepairHoldTimeoutWorkItem == nil else { return }
        let workItem = DispatchWorkItem { [weak self] in
            self?.releaseSyncRepairHold()
        }
        syncRepairHoldTimeoutWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.syncRepairHoldTimeoutSeconds, execute: workItem)
    }

    private func releaseSyncRepairHold() {
        syncRepairWorkItem?.cancel()
        syncRepairWorkItem = nil
        syncRepairHoldTimeoutWorkItem?.cancel()
        syncRepairHoldTimeoutWorkItem = nil
        syncRepairHoldReleased = true
        mergeMessageList()
    }

    private func placeholderSignature(_ message: MessageInfo) -> String {
        let mediaPath = MessageListPlaceholderStore.localMediaPath(of: message) ?? ""
        let thumbnailPath: String
        switch message.messagePayload {
        case .video(let payload): thumbnailPath = payload.videoSnapshotPath ?? ""
        case .image(let payload): thumbnailPath = payload.largeImagePath ?? ""
        default: thumbnailPath = ""
        }
        return "\(message.msgID)|\(thumbnailPath)|\(mediaPath)|\(message.uploadMediaProgress)"
    }

    private func visiblePlaceholderSignatures() -> [String] {
        return visiblePlaceholders().map { placeholderSignature($0) }
    }

    private static func addReactionFailureText(code: Int) -> String {
        switch code {
        case reactionCountLimitCode:
            return LocalizedChatString("MessageReactionCountLimit")
        case reactionUserCountLimitCode:
            return LocalizedChatString("MessageReactionUserCountLimit")
        default:
            return LocalizedChatString("MessageReactionFailed")
        }
    }

    private func makeOptimisticReactionList(from list: [MessageReaction], reactionID: String, add: Bool) -> [MessageReaction] {
        var list = list
        guard let index = list.firstIndex(where: { $0.reactionID == reactionID }) else {
            if add {
                var reaction = MessageReaction(reactionID: reactionID)
                reaction.reactedByMyself = true
                reaction.totalUserCount = 1
                if let me = selfUserProfile() { reaction.partialUserList = [me] }
                list.append(reaction)
            }
            return list
        }

        var reaction = list[index]
        if add, !reaction.reactedByMyself {
            reaction.reactedByMyself = true
            reaction.totalUserCount += 1

            if let me = selfUserProfile() { reaction.partialUserList.append(me) }
        } else if !add, reaction.reactedByMyself {
            reaction.reactedByMyself = false
            reaction.totalUserCount = max(reaction.totalUserCount - 1, 0)
            if let myID = currentUserID { reaction.partialUserList.removeAll { $0.userID == myID } }
        }

        if reaction.totalUserCount <= 0 {
            list.remove(at: index)
        } else {
            list[index] = reaction
        }
        return list
    }

    private func selfUserProfile() -> UserProfile? {
        return LoginStore.shared.state.value.loginUserInfo
    }

    private static func date(from timestamp: Int64?) -> Date? {
        guard let timestamp = timestamp else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(timestamp))
    }

    private static func sendPayload(from message: MessageInfo) -> SendMessagePayload? {
        guard let payload = message.messagePayload else { return nil }
        switch payload {
        case .text(let text):
            return .text(TextSendMessagePayload(text: text.text))
        case .custom(let custom):
            return .custom(CustomSendMessagePayload(
                customData: custom.customData,
                description: custom.description,
                extensionInfo: custom.extensionInfo
            ))
        case .image(let image):
            guard let imagePath = image.originalImagePath else { return nil }
            return .image(ImageSendMessagePayload(
                imagePath: imagePath,
                imageWidth: image.originalImageWidth,
                imageHeight: image.originalImageHeight
            ))
        case .audio(let audio):
            guard let audioPath = audio.audioPath else { return nil }
            return .audio(AudioSendMessagePayload(audioFilePath: audioPath, duration: audio.audioDuration))
        case .video(let video):
            guard let videoPath = video.videoPath,
                  let snapshotPath = video.videoSnapshotPath else { return nil }
            return .video(VideoSendMessagePayload(
                videoFilePath: videoPath,
                videoType: video.videoType ?? "mp4",
                duration: video.videoDuration,
                snapshotPath: snapshotPath,
                snapshotWidth: video.videoSnapshotWidth,
                snapshotHeight: video.videoSnapshotHeight
            ))
        case .file(let file):
            guard let filePath = file.filePath else { return nil }
            return .file(FileSendMessagePayload(
                filePath: filePath,
                fileName: file.fileName ?? URL(fileURLWithPath: filePath).lastPathComponent,
                fileSize: file.fileSize
            ))
        case .face(let face):
            return .face(FaceSendMessagePayload(index: face.faceIndex, data: face.faceData ?? ""))
        case .tips, .merged, .stream:
            return nil
        }
    }

    private func logIfFailed(_ result: Result<Void, ErrorInfo>, action: String) {
        if case .failure(let error) = result {
            print("MessageListViewModel: \(action) failed: \(error.code), \(error.message)")
        }
    }
}

private final class GroupAtInfoFetchHandler: GetConversationInfoCompletionHandler {
    private let onResult: ([GroupAtInfo]) -> Void

    init(onResult: @escaping ([GroupAtInfo]) -> Void) {
        self.onResult = onResult
    }

    func onSuccess(conversationInfo: ConversationInfo) {
        onResult(conversationInfo.groupAtInfoList ?? [])
    }

    func onFailure(code: Int, desc: String) {
        onResult([])
    }
}

private final class TranslationAtUserLookupHandler: GetContactInfoCompletionHandler {
    private let onSuccessBlock: ([ContactInfo]) -> Void
    private let onFailureBlock: (Int, String) -> Void

    init(onSuccess: @escaping ([ContactInfo]) -> Void, onFailure: @escaping (Int, String) -> Void) {
        self.onSuccessBlock = onSuccess
        self.onFailureBlock = onFailure
    }

    func onSuccess(contactInfoList: [ContactInfo]) {
        onSuccessBlock(contactInfoList)
    }

    func onFailure(code: Int, desc: String) {
        onFailureBlock(code, desc)
    }
}

struct TranslationSplitResult: Equatable {
    let result: [String]
    let text: [String]
    let textIndex: [Int]
}

enum TranslationTextParser {
    private static let customEmojiRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "\\[[a-zA-Z0-9_\\u4e00-\\u9fa5]+\\]",
        options: [.caseInsensitive]
    )

    private static let unicodeEmojiRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?:[\u{1F1E6}-\u{1F1FF}]{2}|[#*0-9]\u{FE0F}?\u{20E3}|(?:\\p{Emoji_Presentation}|\\p{Emoji}\u{FE0F})(?:[\u{1F3FB}-\u{1F3FF}]|\u{FE0F}|[\u{E0020}-\u{E007E}]+\u{E007F})?(?:\u{200D}(?:[\u{1F1E6}-\u{1F1FF}]{2}|(?:\\p{Emoji_Presentation}|\\p{Emoji}\u{FE0F})(?:[\u{1F3FB}-\u{1F3FF}]|\u{FE0F}|[\u{E0020}-\u{E007E}]+\u{E007F})?))*)",
        options: []
    )

    static func registeredEmojiNames() -> Set<String> {
        Set(EmojiManager.shared.getAllEmojis().compactMap { $0.name })
    }

    static func atUserNames(
        atUserList: [String],
        displayNamesByUserID: [String: String],
        allMembersText: String
    ) -> [String] {
        atUserList.map { userID in
            if userID == MentionInfo.atAllUserID {
                return allMembersText
            }
            if let displayName = displayNamesByUserID[userID], !displayName.isEmpty {
                return displayName
            }
            return userID
        }
    }

    static func splitTextByEmojiAndAtUsers(
        _ text: String,
        atUserNames: [String]?,
        registeredEmojiNames: Set<String> = TranslationTextParser.registeredEmojiNames()
    ) -> TranslationSplitResult? {
        guard !text.isEmpty else { return nil }

        let atUsers = (atUserNames ?? []).map { "@\($0) " }
        let atUserRanges = rangeOfAtUsers(atUsers, in: text)
        guard let atSplit = splitArrayWithRanges(atUserRanges, in: text) else {
            return nil
        }

        let atUserIndexes = Set(atSplit.matchedIndexes)
        var result: [String] = []
        var textIndex: [Int] = []

        for (index, segment) in atSplit.segments.enumerated() {
            if atUserIndexes.contains(index) {
                result.append(segment)
                continue
            }
            let emojiRanges = matchTextByEmoji(segment, registeredEmojiNames: registeredEmojiNames)
            guard let emojiSplit = splitArrayWithRanges(emojiRanges, in: segment) else {
                continue
            }
            let emojiIndexes = Set(emojiSplit.matchedIndexes)
            for (emojiSegmentIndex, item) in emojiSplit.segments.enumerated() {
                result.append(item)
                let outputIndex = result.count - 1
                if !emojiIndexes.contains(emojiSegmentIndex),
                   !item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    textIndex.append(outputIndex)
                }
            }
        }

        let textSegments = textIndex.compactMap { index -> String? in
            guard index >= 0 && index < result.count else { return nil }
            return result[index]
        }

        return TranslationSplitResult(
            result: result,
            text: textSegments,
            textIndex: textIndex
        )
    }

    static func replacedStringWithArray(
        _ array: [String],
        indexArray: [Int],
        replaceMap: [String: String]?
    ) -> String? {
        guard let replaceMap = replaceMap else { return nil }
        var mutableArray = array
        for index in indexArray {
            guard index >= 0 && index < mutableArray.count else { continue }
            if let replacement = replaceMap[mutableArray[index]] {
                mutableArray[index] = replacement
            }
        }
        return mutableArray.joined()
    }

    private static func rangeOfAtUsers(_ atUsers: [String], in text: String) -> [NSRange] {
        guard !atUsers.isEmpty else { return [] }
        let nsText = text as NSString
        let totalLength = nsText.length
        var atLocations: [Int] = []
        for idx in 0..<totalLength where nsText.character(at: idx) == 64 {
            atLocations.append(idx)
        }
        guard !atLocations.isEmpty else { return [] }

        var matchedRanges: [NSRange] = []
        for atUser in atUsers {
            let atUserLength = (atUser as NSString).length
            guard atUserLength > 0 else { continue }
            var remainingLocations: [Int] = []
            for location in atLocations {
                if location <= totalLength - atUserLength {
                    let candidateRange = NSRange(location: location, length: atUserLength)
                    if nsText.substring(with: candidateRange) == atUser {
                        matchedRanges.append(candidateRange)
                        continue
                    }
                }
                remainingLocations.append(location)
            }
            atLocations = remainingLocations
        }
        return matchedRanges
    }

    private static func matchTextByEmoji(
        _ text: String,
        registeredEmojiNames: Set<String>
    ) -> [NSRange] {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard fullRange.length > 0 else { return [] }

        var ranges: [NSRange] = []
        if let customEmojiRegex = customEmojiRegex {
            for match in customEmojiRegex.matches(in: text, options: [], range: fullRange) {
                let matched = nsText.substring(with: match.range)
                if registeredEmojiNames.contains(matched) {
                    ranges.append(match.range)
                }
            }
        }
        if let unicodeEmojiRegex = unicodeEmojiRegex {
            for match in unicodeEmojiRegex.matches(in: text, options: [], range: fullRange) {
                ranges.append(match.range)
            }
        }
        return ranges
    }

    private static func splitArrayWithRanges(
        _ ranges: [NSRange],
        in text: String
    ) -> (segments: [String], matchedIndexes: [Int])? {
        let nsText = text as NSString
        let totalLength = nsText.length
        guard totalLength > 0 else { return nil }
        guard !ranges.isEmpty else { return ([text], []) }

        let sortedRanges = ranges.sorted { lhs, rhs in
            if lhs.location != rhs.location {
                return lhs.location < rhs.location
            }
            return lhs.length > rhs.length
        }

        var segments: [String] = []
        var matchedIndexes: [Int] = []
        var previous = 0

        for range in sortedRanges {
            guard range.length > 0,
                  range.location >= previous,
                  range.location + range.length <= totalLength else {
                continue
            }
            if range.location > previous {
                segments.append(nsText.substring(with: NSRange(location: previous, length: range.location - previous)))
            }
            segments.append(nsText.substring(with: range))
            matchedIndexes.append(segments.count - 1)
            previous = range.location + range.length
        }

        if previous < totalLength {
            segments.append(nsText.substring(with: NSRange(location: previous, length: totalLength - previous)))
        }

        return (segments, matchedIndexes)
    }
}
