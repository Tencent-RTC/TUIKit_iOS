import AtomicXCore
import Combine
import Foundation
import UIKit

private struct PictureInPictureRegion: Codable, Equatable {
    let userId: String
    let width: Double
    let height: Double
    let x: Double
    let y: Double
    let fillMode: Int
    let streamType: String
    let backgroundColor: String
    let backgroundImage: String?
}

private struct PictureInPictureCanvas: Codable, Equatable {
    let width: Int
    let height: Int
    let backgroundColor: String
}

private struct PictureInPictureParams: Codable, Equatable {
    let enable: Bool
    let cameraBackgroundCapture: Bool?
    let canvas: PictureInPictureCanvas?
    let regions: [PictureInPictureRegion]?

    init(enable: Bool, cameraBackgroundCapture: Bool? = nil,
         canvas: PictureInPictureCanvas? = nil, regions: [PictureInPictureRegion]? = nil)
    {
        self.enable = enable
        self.cameraBackgroundCapture = cameraBackgroundCapture
        self.canvas = canvas
        self.regions = regions
    }
}

private struct PictureInPictureRequest: Codable {
    let api: String
    let params: PictureInPictureParams
}

final class PictureInPictureFeature {
    private enum Layout {
        static let apiName = "configPictureInPicture"
        static let backgroundColor = "#111111"
        static let canvasWidth = 720
        static let canvasHeight = 1280
        static let avatarDiameter: CGFloat = 240
        static let backgroundBlurRadius = 30.0
        static let backgroundBrightness: CGFloat = 0.50
        static let speakingVolume = 10
        static let minSpeakerDisplayInterval: TimeInterval = 5
        static let streamType = "high"
        static let fillMode = 0
        static let dummyUserId = "dummy"
    }

    private var isEnabled = CallKitConfig.shared.enableFloatWindow
    private var lastParams: PictureInPictureParams?
    private var isCallConfigured = false
    private var configuredSelfStatus: CallParticipantStatus?
    private var pipShowingUserId = ""
    private var lastSpeakerSwitchUptime: TimeInterval?
    private var avatarCallId = ""
    private var avatarGeneration = 0
    private var avatarPaths: [String: String] = [:]
    private var requestedAvatarIds = Set<String>()
    private var retiredAvatarPaths: [String] = []
    private var defaultAvatarPath: String?
    private var defaultAvatarRequested = false
    private var defaultAvatarPreparationFinished = false
    private var cancellables = Set<AnyCancellable>()

    init() {
        prepareDefaultAvatar()
        subscribeCallState()
    }

    func setEnabled(_ enable: Bool) {
        isEnabled = enable
        guard enable else {
            isCallConfigured = false
            configuredSelfStatus = nil
            send(PictureInPictureParams(enable: false, cameraBackgroundCapture: false))
            return
        }
        let state = CallStore.shared.state.value
        if !state.activeCall.callId.isEmpty, state.selfInfo.status != .none {
            refresh()
        } else {
            send(PictureInPictureParams(enable: true, cameraBackgroundCapture: true))
        }
    }

    private func subscribeCallState() {
        CallStore.shared.state
            .subscribe(StatePublisherSelector { state -> String in
                let call = state.activeCall
                let members = state.allParticipants
                    .map { "\($0.id)_\($0.status.rawValue)" }
                    .joined(separator: ",")
                return "\(call.callId)|\(state.selfInfo.id)|\(state.selfInfo.status.rawValue)|"
                    + "\(call.mediaType?.rawValue ?? 0)|\(call.chatGroupId)|\(call.inviterId)|"
                    + "\(call.inviteeIds.joined(separator: ","))|\(members)"
            })
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        CallStore.shared.state
            .subscribe(StatePublisherSelector(keyPath: \CallState.speakerVolumes))
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    private func refresh() {
        let state = CallStore.shared.state.value
        let call = state.activeCall
        if avatarCallId != call.callId {
            resetCallScope(callId: call.callId)
        }
        guard isEnabled, !call.callId.isEmpty, state.selfInfo.status != .none else {
            if isCallConfigured {
                isCallConfigured = false
                configuredSelfStatus = nil
                send(PictureInPictureParams(enable: false, cameraBackgroundCapture: false))
            }
            return
        }
        isCallConfigured = true
        if configuredSelfStatus != state.selfInfo.status {
            configuredSelfStatus = state.selfInfo.status
            lastParams = nil
        }
        guard let showingUserId = selectShowingUser(state: state) else { return }
        pipShowingUserId = showingUserId
        let userIds = Set(state.allParticipants.map(\.id) + [state.selfInfo.id, showingUserId])
        loadAvatars(userIds: userIds.filter { !$0.isEmpty }.sorted())
        if avatarPaths[showingUserId] == nil, defaultAvatarPath == nil,
           !defaultAvatarPreparationFinished, CallKitResources.image(named: "callkit_default_avatar") != nil {
            prepareDefaultAvatar()
            return
        }
        let canvas = PictureInPictureCanvas(width: Layout.canvasWidth,
                                            height: Layout.canvasHeight,
                                            backgroundColor: Layout.backgroundColor)
        let backgroundImage = (avatarPaths[showingUserId] ?? defaultAvatarPath).map { "file://" + $0 }
        let regions = [fullScreenRegion(Layout.dummyUserId, backgroundImage: backgroundImage),
                       fullScreenRegion(showingUserId, backgroundImage: backgroundImage)]
        send(PictureInPictureParams(enable: true, cameraBackgroundCapture: true, canvas: canvas, regions: regions))
    }

    private func selectShowingUser(state: CallState) -> String? {
        let selfInfo = state.selfInfo
        let call = state.activeCall
        guard selfInfo.status != .none else { return nil }
        var remoteIds = Set(state.allParticipants.lazy.filter { $0.status == .accept }.map(\.id))
        remoteIds.remove(selfInfo.id)
        remoteIds.remove("")
        if selfInfo.status == .accept, remoteIds.count <= 1 {
            lastSpeakerSwitchUptime = nil
            return remoteIds.first ?? (selfInfo.id.isEmpty ? nil : selfInfo.id)
        }
        if selfInfo.status == .accept || state.isMultiCall {
            var eligibleIds = remoteIds
            if selfInfo.status == .accept, !selfInfo.id.isEmpty { eligibleIds.insert(selfInfo.id) }
            let current = eligibleIds.contains(pipShowingUserId) ? pipShowingUserId : nil
            if current == nil { lastSpeakerSwitchUptime = nil }
            let fallback = selfInfo.id.isEmpty ? eligibleIds.min() : selfInfo.id
            guard let speakerId = state.speakerVolumes.keys.sorted().first(where: {
                eligibleIds.contains($0) && (state.speakerVolumes[$0] ?? 0) > Layout.speakingVolume
            }) else { return current ?? fallback }
            guard speakerId != current else { return current }
            let now = ProcessInfo.processInfo.systemUptime
            if let current, let lastSwitch = lastSpeakerSwitchUptime,
               now - lastSwitch < Layout.minSpeakerDisplayInterval {
                return current
            }
            lastSpeakerSwitchUptime = now
            return speakerId
        }
        lastSpeakerSwitchUptime = nil
        guard let inviteeId = call.inviteeIds.first else { return nil }
        let remoteUserId = selfInfo.id == inviteeId ? call.inviterId : inviteeId
        let target = call.mediaType == .video ? selfInfo.id : remoteUserId
        return target.isEmpty ? nil : target
    }

    private func send(_ params: PictureInPictureParams) {
        guard params != lastParams else { return }
        let request = PictureInPictureRequest(api: Layout.apiName, params: params)
        guard let data = try? JSONEncoder().encode(request), let json = String(data: data, encoding: .utf8) else {
            CallKitLog.error("configPictureInPicture encode failed")
            return
        }
        lastParams = params
        let region = params.regions?.last
        var imageInfo = "none"
        if let imagePath = region?.backgroundImage, imagePath.hasPrefix("file://") {
            let filePath = String(imagePath.dropFirst(7))
            let exists = FileManager.default.fileExists(atPath: filePath)
            let size = (try? FileManager.default.attributesOfItem(atPath: filePath)[.size] as? NSNumber)?.intValue ?? -1
            imageInfo = "exists=\(exists) size=\(size)"
        }
        CallKitLog.info("configPictureInPicture enable=\(params.enable) regions=\(params.regions?.count ?? 0) "
            + "user=\(region?.userId ?? "-") hasImage=\(region?.backgroundImage != nil) file=[\(imageInfo)]")
        CallStore.shared.callExperimentalAPI(jsonStr: json)
    }

    private func resetCallScope(callId: String) {
        avatarCallId = callId
        avatarGeneration += 1
        retiredAvatarPaths.forEach { try? FileManager.default.removeItem(atPath: $0) }
        retiredAvatarPaths = Array(avatarPaths.values)
        avatarPaths.removeAll()
        requestedAvatarIds.removeAll()
        lastParams = nil
        configuredSelfStatus = nil
        pipShowingUserId = ""
        lastSpeakerSwitchUptime = nil
    }

    private func prepareDefaultAvatar() {
        guard !defaultAvatarRequested else { return }
        defaultAvatarRequested = true
        DispatchQueue.global(qos: .utility).async {
            let path = CallKitResources.image(named: "callkit_default_avatar")
                .flatMap { Self.writePNG($0, userID: "default") }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.defaultAvatarPath = path
                self.defaultAvatarPreparationFinished = true
                self.refresh()
            }
        }
    }

    private func loadAvatars(userIds: [String]) {
        let missing = userIds.filter { !requestedAvatarIds.contains($0) }
        guard !missing.isEmpty else { return }
        requestedAvatarIds.formUnion(missing)
        let generation = avatarGeneration
        CallKitContactLoader.fetch(userIDs: missing, success: { [weak self] infos in
            for info in infos {
                guard let avatarURL = info.avatarURL, !avatarURL.isEmpty else {
                    CallKitLog.info("pip avatar url empty for \(info.userID)")
                    continue
                }
                let userID = info.userID
                CallKitAvatarLoader.image(from: avatarURL) { [weak self] image in
                    guard let self, generation == self.avatarGeneration else { return }
                    guard let image else {
                        CallKitLog.warning("pip avatar download failed for \(userID)")
                        return
                    }
                    DispatchQueue.global(qos: .utility).async { [weak self] in
                        guard let path = Self.writePNG(image, userID: userID, generation: generation) else { return }
                        DispatchQueue.main.async { [weak self] in
                            guard let self, generation == self.avatarGeneration else {
                                try? FileManager.default.removeItem(atPath: path)
                                return
                            }
                            self.avatarPaths[userID] = path
                            if self.pipShowingUserId == userID { self.refresh() }
                        }
                    }
                }
            }
        }, failure: { code, desc in
            CallKitLog.warning("pip avatar getContactInfo failed: code=\(code) desc=\(desc)")
        })
    }

    private static func makePlaceholder(from avatar: UIImage) -> UIImage? {
        guard avatar.size.width > 0, avatar.size.height > 0 else { return nil }
        let canvasSize = CGSize(width: Layout.canvasWidth, height: Layout.canvasHeight)
        let canvas = CGRect(origin: .zero, size: canvasSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        let background = renderer.image { context in
            UIColor(white: 17.0 / 255.0, alpha: 1).setFill()
            context.fill(canvas)
            avatar.draw(in: aspectFillRect(for: avatar.size, in: canvas))
        }
        let blurred = CallKitImageBlur.blurred(background, targetSize: canvasSize,
                                               radius: Layout.backgroundBlurRadius,
                                               brightness: Layout.backgroundBrightness)
        let diameter = Layout.avatarDiameter
        let centeredAvatar = CGRect(x: canvas.midX - diameter / 2, y: canvas.midY - diameter / 2,
                                    width: diameter, height: diameter)
        return renderer.image { context in
            (blurred ?? background).draw(in: canvas)
            if blurred == nil {
                UIColor.black.withAlphaComponent(1 - Layout.backgroundBrightness).setFill()
                context.fill(canvas)
            }
            UIBezierPath(ovalIn: centeredAvatar).addClip()
            avatar.draw(in: aspectFillRect(for: avatar.size, in: centeredAvatar))
        }
    }

    private static func aspectFillRect(for size: CGSize, in bounds: CGRect) -> CGRect {
        let scale = max(bounds.width / size.width, bounds.height / size.height)
        let width = size.width * scale
        let height = size.height * scale
        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }

    private static func writePNG(_ image: UIImage, userID: String, generation: Int? = nil) -> String? {
        guard let data = makePlaceholder(from: image)?.pngData() else {
            CallKitLog.warning("pip avatar png encode failed for \(userID)")
            return nil
        }
        let filename = generation.map { "callkit_avatar_pip_\($0)_\(UUID().uuidString).png" }
            ?? "callkit_avatar_pip_default.png"
        let dest = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(filename)
        do {
            try data.write(to: dest, options: .atomic)
            return dest.path
        } catch {
            CallKitLog.warning("pip avatar png write failed for \(userID): \(error.localizedDescription)")
            return nil
        }
    }

    private func fullScreenRegion(_ userId: String, backgroundImage: String?) -> PictureInPictureRegion {
        return PictureInPictureRegion(userId: userId,
                                      width: 1,
                                      height: 1,
                                      x: 0,
                                      y: 0,
                                      fillMode: Layout.fillMode,
                                      streamType: Layout.streamType,
                                      backgroundColor: Layout.backgroundColor,
                                      backgroundImage: backgroundImage)
    }
}
