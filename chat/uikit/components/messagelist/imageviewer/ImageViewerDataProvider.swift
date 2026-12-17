import Foundation
import Combine
import AtomicXCore
import ImSDK_Plus
import CryptoKit

final class ImageViewerDataProvider {
    private static let mediaPageCount = 20
    private static let maximumScanPages = 50
    private static let maximumResourceAttempts = 3
    private var previewClosed = false
    private var resourcePaths: [String: [String: String]] = [:]
    private var resourceRequests = Set<String>()
    private var resourceAttempts: [String: Int] = [:]
    private var rawMessages: [String: V2TIMMessage] = [:]

    private static let sendingWaitTimeout: TimeInterval = 60

    private static let imageElementType = 0

    private static let videoElementType = 1

    private static let defaultVideoFileExtension = "mp4"

    private(set) var mediaMessages: [MessageInfo] = []

    private let store: MessageListStore?

    private let currentMessage: MessageInfo

    private let fixedMediaMessages: [MessageInfo]?

    private var isLoadingOlder = false

    private var isLoadingNewer = false
    private var messageSubscription: AnyCancellable?
    private var placeholderSubscription: AnyCancellable?
    private var placeholderMessages: [MessageInfo] = []
    private let conversationID: String?
    private var stableMessageIDs: [String: String] = [:]
    private var cachedElements: [String: ImageElement] = [:]
    internal var onElementsUpdated: (([ImageElement]) -> Void)?

    internal func startObserving() {
        stopObserving()
        guard let store else { return }
        messageSubscription = store.state.subscribe(StatePublisherSelector(keyPath: \MessageListState.messageList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] messages in
                guard let self else { return }
                self.refreshExistingMessages(messages + self.placeholderMessages)
            }
        if let conversationID {
            placeholderSubscription = MessageListPlaceholderStore.shared.placeholdersByConversation
                .receive(on: DispatchQueue.main)
                .sink { [weak self] placeholders in
                    guard let self else { return }
                    self.placeholderMessages = placeholders[conversationID] ?? []
                    self.refreshExistingMessages(store.state.value.messageList + self.placeholderMessages)
                }
        }
    }

    internal func stopObserving() {
        messageSubscription?.cancel()
        placeholderSubscription?.cancel()
        messageSubscription = nil
        placeholderSubscription = nil
    }

    internal func refreshElements() -> [ImageElement] {
        refreshExistingMessages(currentMediaMessages())
        return mediaMessages.map { element(from: $0) }
    }

    private func refreshExistingMessages(_ messages: [MessageInfo]) {
        let latest = Dictionary(messages.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        mediaMessages = mediaMessages.map { previous in
            if let updated = latest[previous.id] { return updated }
            guard previous.isSentBySelf, previous.status == .sending, previous.messageType == .image,
                  let path = MessageListPlaceholderStore.localMediaPath(of: previous),
                  let updated = messages.last(where: {
                      $0.isSentBySelf && $0.messageType == .image && $0.status != .sending
                          && MessageListPlaceholderStore.localMediaPath(of: $0) == path
                  }) else { return previous }
            stableMessageIDs[updated.id] = stableMessageIDs[previous.id] ?? previous.id
            cachedElements[updated.id] = cachedElements[previous.id]
            return updated
        }
        onElementsUpdated?(mediaMessages.map { element(from: $0) })
    }

    private func ensureCurrentMessage() {
        if !mediaMessages.contains(where: { (stableMessageIDs[$0.id] ?? $0.id) == currentMessage.id }) {
            mediaMessages.append(currentMessage)
        }
    }

    private var liveMessages: [MessageInfo] = []

    private var liveMessagesByID: [String: MessageInfo] = [:]

    private var liveMessagesCancellable: AnyCancellable?

    private var pendingSendWaits: [String: [(Int, (String?) -> Void)]] = [:]

    private let isCurrentMessagePlaceholder: Bool

    init(conversationID: String,
         currentMessage: MessageInfo,
         liveMessagesPublisher: AnyPublisher<[MessageInfo], Never>? = nil) {
        self.store = MessageListStore.create(conversationID: conversationID)
        self.fixedMediaMessages = nil
        self.currentMessage = currentMessage
        self.conversationID = conversationID
        self.isCurrentMessagePlaceholder = MessageListPlaceholderStoreImpl.shared
            .placeholdersByConversation[conversationID]?
            .contains { $0.msgID == currentMessage.msgID } ?? false
        liveMessagesCancellable = liveMessagesPublisher?
            .receive(on: DispatchQueue.main)
            .sink { [weak self] messages in
                self?.updateLiveMessages(messages)
            }
    }

    init(mediaMessages: [MessageInfo], currentMessage: MessageInfo) {
        self.store = nil
        self.fixedMediaMessages = mediaMessages
        self.currentMessage = currentMessage
        self.conversationID = nil
        self.isCurrentMessagePlaceholder = false
    }

    // MARK: - Load

    func loadInitial(completion: @escaping ([ImageElement], Int) -> Void) {
        _ = element(from: currentMessage)
        if let fixed = fixedMediaMessages {
            mediaMessages = fixed
            ensureCurrentMessage()
            let elements = mediaMessages.map { element(from: $0) }
            let index = mediaMessages.firstIndex { $0.id == currentMessage.id } ?? 0
            DispatchQueue.main.async { completion(elements, index) }
            return
        }
        guard let store = store else { completion([], 0); return }
        mediaMessages = [currentMessage]
        startObserving()
        var option = MessageLoadOption()
        option.pageCount = Self.mediaPageCount
        option.messageTypeList = []
        if isCurrentMessagePlaceholder {
            option.direction = .older
        } else {
            option.direction = .both
            option.cursor = currentMessage
        }
        store.loadMessages(option: option) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { completion([], 0); return }
                let loaded: [MessageInfo]
                if case .failure = result {
                    loaded = []
                } else {
                    loaded = self.currentMediaMessages().map { self.liveVersion(of: $0) }
                    self.refreshExistingMessages(loaded)
                }
                self.mediaMessages = self.mergingCurrentMessage(into: loaded)
                let elements = self.mediaMessages.map { self.element(from: $0) }
                let index = elements.firstIndex { $0.messageID == self.currentMessage.id } ?? 0
                completion(elements, index)
            }
        }
    }

    func loadMore(isOlder: Bool, completion: @escaping ([ImageElement]) -> Void) {
        guard let store = store else { completion([]); return }
        let hasMore = isOlder ? store.state.value.hasOlderMessages : store.state.value.hasNewerMessages
        let isLoading = isOlder ? isLoadingOlder : isLoadingNewer
        guard hasMore, !previewClosed, !isLoading, !mediaMessages.isEmpty else { completion([]); return }
        if isOlder { isLoadingOlder = true } else { isLoadingNewer = true }
        scanMediaPage(isOlder: isOlder, remainingPages: Self.maximumScanPages) { [weak self] elements in
            if isOlder { self?.isLoadingOlder = false } else { self?.isLoadingNewer = false }
            completion(elements)
        }
    }

    private func scanMediaPage(isOlder: Bool, remainingPages: Int, completion: @escaping ([ImageElement]) -> Void) {
        guard !previewClosed, let store else { completion([]); return }
        let previousCursor = isOlder ? store.state.value.messageList.first?.id : store.state.value.messageList.last?.id
        let onLoaded: CompletionClosure = { [weak self] result in
            DispatchQueue.main.async {
                guard let self, !self.previewClosed else { completion([]); return }
                if case .failure = result {
                    completion([])
                    return
                }
                let latest = self.currentMediaMessages().map { self.liveVersion(of: $0) }
                self.refreshExistingMessages(latest)
                var existingIDs = Set(self.mediaMessages.map { self.stableMessageIDs[$0.id] ?? $0.id })
                let newMessages = latest.filter { existingIDs.insert(self.stableMessageIDs[$0.id] ?? $0.id).inserted }
                let nextCursor = isOlder ? store.state.value.messageList.first?.id : store.state.value.messageList.last?.id
                let hasMore = isOlder ? store.state.value.hasOlderMessages : store.state.value.hasNewerMessages
                if newMessages.isEmpty, hasMore, previousCursor != nextCursor, remainingPages > 1 {
                    self.scanMediaPage(isOlder: isOlder, remainingPages: remainingPages - 1, completion: completion)
                    return
                }
                if isOlder {
                    self.mediaMessages = newMessages + self.mediaMessages
                } else {
                    self.mediaMessages += newMessages
                }
                completion(newMessages.map { self.element(from: $0) })
            }
        }
        if isOlder { store.loadOlderMessages(completion: onLoaded) } else { store.loadNewerMessages(completion: onLoaded) }
    }

    internal func cancelPreviewResources() {
        previewClosed = true
        pendingSendWaits.values.flatMap { $0 }.forEach { $0.1(nil) }
        pendingSendWaits.removeAll()
    }

    internal func preparePreview(messageID: String) {
        guard !previewClosed, let message = mediaMessages.first(where: { (stableMessageIDs[$0.id] ?? $0.id) == messageID }) else { return }
        switch message.messagePayload {
        case .image(let payload):
            if Self.localFile(payload.thumbImagePath, payload.largeImagePath, payload.originalImagePath) == nil {
                fetchResource(message: message, kind: "thumbnail") { _ in }
            }
            if Self.localFile(payload.originalImagePath) == nil {
                fetchResource(message: message, kind: "original") { [weak self] path in
                    if path == nil { self?.fetchResource(message: message, kind: "standard") { _ in } }
                }
            }
        case .video(let payload):
            if Self.localFile(payload.videoSnapshotPath) == nil {
                fetchResource(message: message, kind: "snapshot") { _ in }
            }
        default:
            break
        }
    }

    private func findRawMessage(_ message: MessageInfo, completion: @escaping (V2TIMMessage?) -> Void) {
        if let raw = rawMessages[message.msgID] { completion(raw); return }
        guard !message.msgID.isEmpty else { completion(nil); return }
        V2TIMManager.sharedInstance().findMessages(messageIDList: [message.msgID], succ: { [weak self] messages in
            DispatchQueue.main.async {
                guard let self, !self.previewClosed else { completion(nil); return }
                let raw = messages?.first { $0.msgID == message.msgID }
                self.rawMessages[message.msgID] = raw
                completion(raw)
            }
        }, fail: { _, _ in
            DispatchQueue.main.async {
                completion(nil)
            }
        })
    }

    private func fetchResource(message: MessageInfo, kind: String, completion: @escaping (String?) -> Void) {
        guard !previewClosed else { completion(nil); return }
        let id = stableMessageIDs[message.id] ?? message.id
        if let path = Self.localFile(resourcePaths[id]?[kind]), Self.hasCachedData(at: path) { completion(path); return }
        let key = id + ":" + kind
        guard !resourceRequests.contains(key), resourceAttempts[key, default: 0] < Self.maximumResourceAttempts else { completion(nil); return }
        resourceRequests.insert(key)
        resourceAttempts[key, default: 0] += 1
        findRawMessage(message) { [weak self] raw in
            guard let self else { completion(nil); return }
            guard !self.previewClosed, let raw else {
                self.resourceRequests.remove(key)
                completion(nil)
                return
            }
            let cacheScope = "\(LoginStore.shared.sdkAppID):\(V2TIMManager.sharedInstance().getLoginUser() ?? "")"
            let digest = SHA256.hash(data: Data("\(cacheScope):\(key)".utf8)).map { String(format: "%02x", $0) }.joined()
            let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("media-preview", isDirectory: true)
            do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) } catch {
                self.resourceRequests.remove(key)
                completion(nil)
                return
            }
            // AVPlayer infers the container type of a local file from its extension; an extension-less cache file
            // cannot be played (black screen with the "playback failed" glyph), so cached videos keep their type.
            let fileName = kind == "video" ? digest + "." + Self.videoFileExtension(raw.videoElem?.videoType) : digest
            let path = directory.appendingPathComponent(fileName).path
            let downloadPath = path + "." + UUID().uuidString + ".partial"
            let finish: (Bool) -> Void = { [weak self] success in
                DispatchQueue.main.async {
                    defer { try? FileManager.default.removeItem(atPath: downloadPath) }
                    guard let self else { completion(nil); return }
                    self.resourceRequests.remove(key)
                    guard !self.previewClosed else { completion(nil); return }
                    if success, Self.hasCachedData(at: downloadPath), !Self.hasCachedData(at: path) {
                        do {
                            if FileManager.default.fileExists(atPath: path) { try FileManager.default.removeItem(atPath: path) }
                            try FileManager.default.moveItem(atPath: downloadPath, toPath: path)
                        } catch {
                            completion(nil)
                            return
                        }
                    }
                    let exists = success && Self.hasCachedData(at: path)
                    if exists {
                        self.resourcePaths[id, default: [:]][kind] = path
                        self.onElementsUpdated?(self.mediaMessages.map { self.element(from: $0) })
                    }
                    completion(exists ? path : nil)
                }
            }
            if Self.hasCachedData(at: path) { finish(true); return }
            let failure: V2TIMFail = { _, _ in
                finish(false)
            }
            if kind == "snapshot", let video = raw.videoElem {
                video.downloadSnapshot(path: downloadPath, progress: nil, succ: { finish(true) }, fail: failure)
            } else if kind == "video", let video = raw.videoElem {
                video.downloadVideo(path: downloadPath, progress: nil, succ: { finish(true) }, fail: failure)
            } else if let images = raw.imageElem?.imageList {
                let type: V2TIMImageType = kind == "thumbnail" ? .IMAGE_TYPE_THUMB : (kind == "standard" ? .IMAGE_TYPE_LARGE : .IMAGE_TYPE_ORIGIN)
                guard let image = images.first(where: { $0.type == type }) ?? images.first else { finish(false); return }
                image.downloadImage(path: downloadPath, progress: nil, succ: { finish(true) }, fail: failure)
            } else {
                finish(false)
            }
        }
    }

    private static func videoFileExtension(_ videoType: String?) -> String {
        let type = (videoType ?? "").trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        guard !type.isEmpty, type.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return defaultVideoFileExtension
        }
        return type
    }

    private static func hasCachedData(at path: String) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return ((attributes?[.size] as? NSNumber)?.intValue ?? 0) > 0
    }

    // MARK: - Video Download

    func downloadVideo(messageID: String, completion: @escaping (String?) -> Void) {
        guard let index = mediaMessages.firstIndex(where: { (stableMessageIDs[$0.id] ?? $0.id) == messageID }) else { completion(nil); return }
        downloadVideo(at: index, completion: completion)
    }

    func downloadVideo(at index: Int, completion: @escaping (String?) -> Void) {
        guard index >= 0, index < mediaMessages.count else { completion(nil); return }
        let message = latestVersion(of: mediaMessages[index])
        mediaMessages[index] = message
        guard message.messageType == .video else { completion(nil); return }
        if let localVideo = Self.localVideoFile(from: message) {
            completion(localVideo)
            return
        }
        if message.status == .sending, liveMessagesCancellable != nil {
            waitUntilSent(message: message, index: index, completion: completion)
            return
        }
        fetchResource(message: message, kind: "video", completion: completion)
    }

    private func waitUntilSent(message: MessageInfo, index: Int, completion: @escaping (String?) -> Void) {
        let key = message.msgID
        pendingSendWaits[key, default: []].append((index, completion))
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.sendingWaitTimeout) { [weak self] in
            guard let self, let waits = self.pendingSendWaits.removeValue(forKey: key) else { return }
            waits.forEach { $0.1(nil) }
        }
    }

    private func updateLiveMessages(_ messages: [MessageInfo]) {
        liveMessages = messages
        liveMessagesByID = Dictionary(
            messages.filter { !$0.msgID.isEmpty }.map { ($0.msgID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        resumePendingSendWaits()
    }

    private func resumePendingSendWaits() {
        guard !pendingSendWaits.isEmpty else { return }
        for (key, waits) in pendingSendWaits {
            guard let index = mediaMessages.firstIndex(where: { $0.msgID == key }) else { continue }
            let latest = latestVersion(of: mediaMessages[index])
            guard latest.status != .sending || Self.localVideoFile(from: latest) != nil else { continue }
            pendingSendWaits.removeValue(forKey: key)
            for (_, completion) in waits {
                downloadVideo(at: index, completion: completion)
            }
        }
    }

    private func latestVersion(of message: MessageInfo) -> MessageInfo {
        if let live = liveMessagesByID[message.msgID] {
            return live
        }
        guard !liveMessages.isEmpty, message.isSentBySelf, message.messageType == .video else { return message }
        if let mediaPath = MessageListPlaceholderStore.localMediaPath(of: message),
           let matched = liveMessages.first(where: { MessageListPlaceholderStore.localMediaPath(of: $0) == mediaPath }) {
            return matched
        }
        guard message.status == .sending else { return message }
        let knownIDs = Set(mediaMessages.map(\.msgID))
        let placeholderTimestamp = message.timestamp ?? 0
        return liveMessages.last {
            $0.isSentBySelf
                && $0.messageType == .video
                && !knownIDs.contains($0.msgID)
                && ($0.timestamp ?? 0) >= placeholderTimestamp
        } ?? message
    }

    private static func localVideoFile(from message: MessageInfo) -> String? {
        guard case .video(let payload) = message.messagePayload else { return nil }
        return localFile(payload.videoPath)
    }

    // MARK: - Helpers

    func element(from message: MessageInfo) -> ImageElement {
        let messageID = stableMessageIDs[message.id] ?? message.id
        let downloaded = resourcePaths[messageID] ?? [:]
        if message.messageType == .image, case .image(let payload) = message.messagePayload {
            let previous = cachedElements[message.id]
            let sources = Self.uniqueSources([
                downloaded["original"], payload.originalImagePath, payload.originalImageURL,
                downloaded["standard"], payload.largeImagePath, payload.largeImageURL,
                downloaded["thumbnail"], payload.thumbImagePath, payload.thumbImageURL
            ] + (previous?.imageSources ?? []).map { Optional($0) })
            let thumbnails = Self.uniqueSources([
                downloaded["thumbnail"], payload.thumbImagePath, downloaded["standard"], payload.largeImagePath,
                payload.thumbImageURL, payload.largeImageURL
            ] + (previous?.thumbnailSources ?? []).map { Optional($0) })
            let source = Self.localFile(downloaded["original"], payload.originalImagePath, downloaded["standard"], payload.largeImagePath,
                                        downloaded["thumbnail"], payload.thumbImagePath)
                ?? Self.nonEmpty(payload.originalImageURL, payload.largeImageURL, payload.thumbImageURL)
                ?? previous?.imagePath ?? ""
            let element = ImageElement(type: Self.imageElementType, imagePath: source, videoPath: "", messageID: messageID,
                                       imageSources: sources, thumbnailSources: thumbnails)
            cachedElements[message.id] = element
            return element
        }
        if message.messageType == .video, case .video(let payload) = message.messagePayload {
            let snapshot = Self.localFile(downloaded["snapshot"], payload.videoSnapshotPath)
                ?? Self.nonEmpty(payload.videoSnapshotURL)
                ?? ""
            let video = Self.localFile(downloaded["video"]) ?? Self.videoSource(from: message)
            return ImageElement(type: Self.videoElementType, imagePath: snapshot, videoPath: video ?? "", messageID: messageID)
        }
        if let previous = cachedElements[message.id] { return previous }
        let isVideo = message.messageType == .video
        return ImageElement(type: isVideo ? Self.videoElementType : Self.imageElementType, imagePath: "", videoPath: "", messageID: messageID)
    }

    private func currentMediaMessages() -> [MessageInfo] {
        let messages = store?.state.value.messageList.filter { $0.messageType == .image || $0.messageType == .video } ?? []
        let ids = Set(messages.map { $0.id })
        let sentPaths = Set(messages.compactMap { MessageListPlaceholderStore.localMediaPath(of: $0) })
        let placeholders = placeholderMessages.filter {
            guard !ids.contains($0.id) else { return false }
            guard let path = MessageListPlaceholderStore.localMediaPath(of: $0) else { return true }
            return !sentPaths.contains(path)
        }
        return messages + placeholders
    }

    private func liveVersion(of message: MessageInfo) -> MessageInfo {
        return liveMessagesByID[message.msgID] ?? message
    }

    private func mergingCurrentMessage(into messages: [MessageInfo]) -> [MessageInfo] {
        var merged = messages
        if let index = merged.firstIndex(where: { $0.id == currentMessage.id }) {
            merged[index] = currentMessage
            return merged
        }
        if merged.contains(where: { stableMessageIDs[$0.id] == currentMessage.id }) {
            return merged
        }
        let currentTimestamp = currentMessage.timestamp ?? Int64.max
        let insertIndex = merged.firstIndex { ($0.timestamp ?? 0) > currentTimestamp } ?? merged.count
        merged.insert(currentMessage, at: insertIndex)
        return merged
    }

    private static func videoSource(from message: MessageInfo) -> String? {
        guard case .video(let payload) = message.messagePayload else { return nil }
        return localFile(payload.videoPath) ?? nonEmpty(payload.videoURL)
    }

    private static func uniqueSources(_ values: [String?]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { value in
            guard let value, !value.isEmpty, seen.insert(value).inserted else { return nil }
            return value
        }
    }

    private static func localFile(_ paths: String?...) -> String? {
        for case let path? in paths where !path.isEmpty && FileManager.default.fileExists(atPath: path) {
            return path
        }
        return nil
    }

    private static func nonEmpty(_ values: String?...) -> String? {
        for case let value? in values where !value.isEmpty {
            return value
        }
        return nil
    }
}
