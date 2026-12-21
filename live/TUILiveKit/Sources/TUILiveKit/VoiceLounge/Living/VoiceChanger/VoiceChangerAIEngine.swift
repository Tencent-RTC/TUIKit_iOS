import Combine
import CryptoKit
import Foundation
import TXLiteAVSDK_Professional

/// LiteAV receives the verified ZIP itself and its server-provided version; the SDK owns extraction.
@MainActor enum VoiceChangerAIEngine {
    private static let timbreMap: [String: String] = [
        "linmingyuan": "1female_lzl", "nanzhubo": "1female_cherrybiluo", "sajiaonv": "sajiaonv",
        "nvdaxuesheng": "nvdaxuesheng", "dashu": "dashu", "badaozongcai": "gaolengxuezhang",
        "luolimeimei": "luolimeimei", "aojiaonaigou": "aojiaonaigou",
    ]

    static let modelDownload = VoiceChangerModelDownload(
        directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent(
            "VoiceChangerAIModel", isDirectory: true),
        configURL: URL(string: "https://liteav.sdk.qcloud.com/app/res/aivc/config.json"),
        archiveURL: URL(string: "https://liteav.sdk.qcloud.com/app/res/aivc/aivc_model.zip"))
    static let unsupported: Bool = {
        let response: String? = TRTCCloud.sharedInstance().callExperimentalAPI(
            #"{"api":"queryDeviceScore","params":{}}"#)
        // LiteAV can return zero when it cannot score the device.
        guard let response, let score = Int(response.trimmingCharacters(in: .whitespacesAndNewlines)), score > 0 else {
            log("queryDeviceScore did not return a valid score")
            return false
        }
        log("queryDeviceScore returned \(score)")
        // Match the CPU gate in LiteAV's setAIVoiceChanger.
        return score <= 42
    }()
    static var canUseAI: Bool { !unsupported && modelDownload.readyModel != nil }

    private static var licenceApplied = false
    private static var licencePending = false
    private static var pendingRole:
        (name: String, canApply: (() -> Bool)?, onFailure: (() -> Void)?, onApplied: (() -> Void)?, showFailure: Bool)?
    private static var modelSubscription: AnyCancellable?
    private static var lastSentModel: VoiceChangerModelDownload.Model?
    private static var lastFailureTipAt: TimeInterval = -.infinity
    private static let licenceObserver = LicenceObserver()

    static func prepareModel() {
        guard !unsupported else { return }
        modelDownload.prepare()
        applyLicenceIfNeeded()
    }

    @discardableResult static func apply(
        roleID: String, forCard: Bool = false, canApply: (() -> Bool)? = nil, onFailure: (() -> Void)? = nil,
        onApplied: (() -> Void)? = nil
    ) -> Bool {
        guard !unsupported, let name = timbreMap[roleID], forCard || canUseAI else {
            onFailure?()
            return false
        }
        applyLicenceIfNeeded()
        modelSubscription = nil
        pendingRole = (name, canApply, onFailure, onApplied, !forCard)
        if let model = modelDownload.readyModel { return applyPendingRole(model: model) }
        // Magic cards may arrive before the panel has ever been opened. Ordinary UI actions never start a download.
        modelSubscription = modelDownload.states.dropFirst().sink { state in
            switch state {
            case .ready(let model):
                modelSubscription = nil
                _ = applyPendingRole(model: model)
            case .failed:
                modelSubscription = nil
                let role = pendingRole
                pendingRole = nil
                if role?.canApply?() != false { role?.onFailure?() }
            default: break
            }
        }
        modelDownload.prepare()
        return true
    }

    static func reset() {
        pendingRole = nil
        modelSubscription = nil
        // No local ZIP is required just to clear a role that never reached the SDK.
        if let model = lastSentModel {
            lastSentModel = nil
            _ = send(name: "none", model: model)
        }
    }

    private static func applyPendingRole(model: VoiceChangerModelDownload.Model) -> Bool {
        guard let role = pendingRole, !unsupported else { return false }
        guard !licencePending else { return true }
        pendingRole = nil
        guard role.canApply?() != false else { return false }
        let applied = send(name: role.name, model: model, showFailure: role.showFailure)
        if applied { role.onApplied?() } else { role.onFailure?() }
        return applied
    }

    private static func send(name: String, model: VoiceChangerModelDownload.Model, showFailure: Bool = true) -> Bool {
        struct Request: Encodable {
            struct Parameters: Encodable {
                let name: String;
                let version: Int;
                let path: String
            }
            let api = "setAIVoiceChanger"
            let params: Parameters
        }
        struct Reply: Decodable { let errorCode: Int }
        do {
            let request = Request(params: .init(name: name, version: model.version, path: model.url.path))
            let json = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
            if name != "none" { lastSentModel = model }
            let response: String? = TRTCCloud.sharedInstance().callExperimentalAPI(json)
            guard name != "none" else { return true }
            // LiteAV can accept the request without a synchronous response body.
            guard let body = response, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return true
            }
            let reply = try JSONDecoder().decode(Reply.self, from: Data(body.utf8))
            guard reply.errorCode != 0 else { return true }
            log("setAIVoiceChanger failed code=\(reply.errorCode)")
        } catch { log("setAIVoiceChanger could not encode or decode response") }
        let now = ProcessInfo.processInfo.systemUptime
        if showFailure, now - lastFailureTipAt >= 3 {
            lastFailureTipAt = now
            LiveToast.show(LiveKitResources.localizedString("tuilivekit.voiceroom.voice.apply_failed"))
        }
        return false
    }

    private static func applyLicenceIfNeeded() {
        guard !licenceApplied, !licenceURL.isEmpty, !licenceKey.isEmpty else { return }
        licenceApplied = true
        licencePending = true
        licenceObserver.install()
        TXLiveBase.setLicenceURL(licenceURL, key: licenceKey)
    }

    // Existing LiteAV integration credentials.
    static var licenceURL = "https://1252463788.trtcube-license.cn/license/v2/1252463788_1/v_cube.license"
    static var licenceKey = "f5109b0ec0ba0027f809cb947d204c65"

    fileprivate static func onLicenceLoaded(result: Int32) {
        guard licencePending else { return }
        licencePending = false
        log("onLicenceLoaded result=\(result)")
        // A reset clears pendingRole before this callback; a missing model still belongs to the download callback.
        if let model = modelDownload.readyModel { _ = applyPendingRole(model: model) }
    }

    private static func log(_ message: String) { LiveKitLog.info("[AIVoiceChanger] \(message)") }
}

private final class LicenceObserver: NSObject, TXLiveBaseDelegate {
    private weak var previous: TXLiveBaseDelegate?

    func install() {
        let base = TXLiveBase.sharedInstance()
        if base.delegate !== self { previous = base.delegate }
        base.delegate = self
    }

    func onLicenceLoaded(_ result: Int32, reason: String) {
        DispatchQueue.main.async { VoiceChangerAIEngine.onLicenceLoaded(result: result) }
        previous?.onLicenceLoaded?(result, reason: reason)
    }

    override func responds(to aSelector: Selector!) -> Bool {
        if aSelector == #selector(TXLiveBaseDelegate.onLicenceLoaded(_:reason:)) { return true }
        if super.responds(to: aSelector) { return true }
        return previous?.responds(to: aSelector) ?? false
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let previous, previous.responds(to: aSelector) { return previous }
        return super.forwardingTarget(for: aSelector)
    }
}

// MARK: - AI model download

@MainActor final class VoiceChangerModelDownload {
    struct Model: Equatable, Sendable {
        let version: Int
        let url: URL
    }

    enum State: Equatable { case idle, checkingCache, downloading(Int), ready(Model), failed }

    private let state = CurrentValueSubject<State, Never>(.idle)
    var states: AnyPublisher<State, Never> { state.eraseToAnyPublisher() }
    var readyModel: Model? {
        guard case .ready(let model) = state.value, FileManager.default.fileExists(atPath: model.url.path) else {
            return nil
        }
        return model
    }

    private let cache: ModelCache?
    private let configURL: URL?
    private let archiveURL: URL?
    private var attemptGeneration = 0

    init(directory: URL?, configURL: URL?, archiveURL: URL?) {
        cache = directory.map { ModelCache(directory: $0) }
        self.configURL = configURL
        self.archiveURL = archiveURL
    }

    func prepare() {
        switch state.value {
        case .checkingCache, .downloading: return
        default: break
        }
        guard readyModel == nil else { return }
        state.send(.checkingCache)
        Task { await download() }
    }

    private func download() async {
        guard let cache else {
            state.send(.failed)
            return
        }
        if let saved = await Task.detached(operation: { cache.restore() }).value {
            state.send(.ready(cache.model(for: saved)))
            return
        }
        guard let configURL, let archiveURL else {
            state.send(.failed)
            return
        }
        var manifest: ModelManifest?
        // First request + three automatic retries; only prepare() starts a new round after failure.
        for attempt in 1...4 {
            attemptGeneration += 1
            let generation = attemptGeneration
            if state.value != .downloading(0) { state.send(.downloading(0)) }
            do {
                if manifest == nil { manifest = try await Self.fetchManifest(configURL) }
                guard let manifest else { throw DownloadError.invalidManifest }
                let model = try await withCheckedThrowingContinuation { continuation in
                    let transfer = ModelTransfer(
                        commit: { try cache.publish(download: $0, manifest: manifest) },
                        progress: { [weak self] percent in
                            DispatchQueue.main.async {
                                guard let self, self.attemptGeneration == generation,
                                    case .downloading(let rendered) = self.state.value, percent > rendered
                                else { return }
                                self.state.send(.downloading(percent))
                            }
                        }, completion: { continuation.resume(with: $0) })
                    transfer.start(archiveURL)
                }
                state.send(.ready(model))
                return
            } catch { LiveKitLog.info("[AIVoiceChanger] model attempt \(attempt) failed: \(type(of: error))") }
        }
        state.send(.failed)
    }

    private static func fetchManifest(_ url: URL) async throws -> ModelManifest {
        try await withCheckedThrowingContinuation { continuation in
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            URLSession.shared.dataTask(with: request) { data, response, error in
                guard error == nil, (response as? HTTPURLResponse)?.statusCode == 200, let data else {
                    continuation.resume(throwing: DownloadError.configUnavailable)
                    return
                }
                continuation.resume(with: Result { try ModelManifest.decode(data) })
            }.resume()
        }
    }
}

private enum DownloadError: Error { case configUnavailable, invalidManifest, invalidArchive }

private struct ModelManifest: Codable, Equatable, Sendable {
    let version: Int
    let md5: String

    static func decode(_ data: Data) throws -> Self {
        let manifest = try JSONDecoder().decode(Self.self, from: data)
        let digest = manifest.md5.lowercased()
        guard manifest.version > 0, digest.utf8.count == 32,
            digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw DownloadError.invalidManifest }
        return Self(version: manifest.version, md5: digest)
    }
}

private struct ModelCache: Sendable {
    let directory: URL
    private var index: URL { directory.appendingPathComponent("config.json") }

    func model(for manifest: ModelManifest) -> VoiceChangerModelDownload.Model {
        .init(
            version: manifest.version, url: directory.appendingPathComponent("\(manifest.version)-\(manifest.md5).zip"))
    }

    func restore() -> ModelManifest? {
        guard let data = try? Data(contentsOf: index), let manifest = try? ModelManifest.decode(data),
            (try? Self.digest(of: model(for: manifest).url)) == manifest.md5
        else {
            prune(keeping: [])
            return nil
        }
        prune(keeping: [index, model(for: manifest).url])
        return manifest
    }

    func publish(download: URL, manifest: ModelManifest) throws -> VoiceChangerModelDownload.Model {
        guard try Self.digest(of: download) == manifest.md5 else { throw DownloadError.invalidArchive }
        let fileManager = FileManager.default
        let result = model(for: manifest)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let staging = directory.appendingPathComponent("\(UUID().uuidString).part")
        // CP-RULE-025 例外：清理失败不覆盖下载错误；下次读取缓存会再次清除残留。
        defer { try? fileManager.removeItem(at: staging) }
        try fileManager.moveItem(at: download, to: staging)
        try fileManager.moveItem(at: staging, to: result.url)
        do { try JSONEncoder().encode(manifest).write(to: index, options: .atomic) } catch {
            // CP-RULE-025 例外：索引仍指向旧模型；下次读取缓存会再次清除残留。
            try? fileManager.removeItem(at: result.url)
            throw error
        }
        prune(keeping: [index, result.url])
        return result
    }

    private func prune(keeping files: Set<URL>) {
        let fileManager = FileManager.default
        // CP-RULE-025 例外：这是专用缓存目录，首次运行可能不存在；回收失败不影响已验证的模型。
        guard let items = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        let keptNames = Set(files.map(\.lastPathComponent))
        for item in items where !keptNames.contains(item.lastPathComponent) { try? fileManager.removeItem(at: item) }
    }

    private static func digest(of url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        // CP-RULE-025 例外：关闭只读句柄失败不影响校验结果。
        defer { try? file.close() }
        var md5 = Insecure.MD5()
        while let data = try file.read(upToCount: 1_048_576), !data.isEmpty { md5.update(data: data) }
        return md5.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

private final class ModelTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let commit: (URL) throws -> VoiceChangerModelDownload.Model
    private let progress: (Int) -> Void
    private let completion: (Result<VoiceChangerModelDownload.Model, Error>) -> Void
    // The URLSession delegate queue serializes writes and reads of the result.
    private var result: Result<VoiceChangerModelDownload.Model, Error>?

    init(
        commit: @escaping (URL) throws -> VoiceChangerModelDownload.Model, progress: @escaping (Int) -> Void,
        completion: @escaping (Result<VoiceChangerModelDownload.Model, Error>) -> Void
    ) {
        self.commit = commit
        self.progress = progress
        self.completion = completion
    }

    func start(_ url: URL) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        session.downloadTask(with: url).resume()
        session.finishTasksAndInvalidate()
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let percent = min(99, Int(100 * Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        progress(percent)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else {
            result = .failure(DownloadError.invalidArchive)
            return
        }
        // URLSession owns this temporary URL until this delegate call returns.
        result = Result { try commit(location) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        completion(result ?? .failure(error ?? DownloadError.invalidArchive))
    }
}
