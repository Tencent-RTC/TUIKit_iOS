import AtomicXCore
import Foundation
import TXLiteAVSDK_Professional
import UIKit

/// 角色样音仅在 TRTC 本地播放，期间暂时将麦克风采集音量置零，防止外放回采。
final class VoiceChangerPreviewClip {
    static let shared = VoiceChangerPreviewClip()

    private var nextID: Int32 = -1
    private var playbackID: Int32?
    private var onFinish: (() -> Void)?
    private var captureVolume: Int?
    private var pendingRoomVolume: Int?
    private var restoreCapture: DispatchWorkItem?
    private var timeout: DispatchWorkItem?
    private var inactiveObserver: NSObjectProtocol?

    private init() {
        inactiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.stop()
        }
    }

    /// 该角色是否有预置样音。
    static func hasClip(for roleID: String) -> Bool {
        LiveKitResources.bundle.url(forResource: roleID, withExtension: "wav", subdirectory: "vc_preview") != nil
    }

    @discardableResult func play(roleID: String, onFinish: @escaping () -> Void) -> Bool {
        guard UIApplication.shared.applicationState == .active,
            let url = LiveKitResources.bundle.url(forResource: roleID, withExtension: "wav", subdirectory: "vc_preview")
        else { return false }
        stop()
        let cloud = TRTCCloud.sharedInstance()
        restoreCapture?.cancel()
        restoreCapture = nil
        if captureVolume == nil { captureVolume = cloud.getAudioCaptureVolume() }
        cloud.setAudioCaptureVolume(0)
        guard cloud.getAudioCaptureVolume() == 0 else {
            scheduleCaptureRestore(cloud)
            return false
        }
        let id = nextID
        nextID -= 1
        playbackID = id
        self.onFinish = onFinish
        let finish = { [weak self] in
            guard let self, self.playbackID == id else { return }
            self.stop()
        }
        let timeout = DispatchWorkItem(block: finish)
        self.timeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(30), execute: timeout)
        let param = TXAudioMusicParam()
        param.id = id
        param.path = url.path
        param.publish = false
        cloud.getAudioEffectManager().startPlayMusic(
            param, onStart: { code in if code != 0 { DispatchQueue.main.async(execute: finish) } },
            onProgress: { _, _ in }, onComplete: { _ in DispatchQueue.main.async(execute: finish) })
        return true
    }

    func stop() {
        guard let id = playbackID else { return }
        playbackID = nil
        timeout?.cancel()
        timeout = nil
        let onFinish = self.onFinish
        self.onFinish = nil
        let cloud = TRTCCloud.sharedInstance()
        cloud.getAudioEffectManager().stopPlayMusic(id)
        scheduleCaptureRestore(cloud)
        onFinish?()
    }

    func setRoomCaptureVolume(_ volume: Int) {
        if captureVolume != nil {
            pendingRoomVolume = volume
        } else {
            DeviceStore.shared.setCaptureVolume(volume: volume)
        }
    }

    func finishCaptureProtection() {
        guard let restoreCapture else { return }
        restoreCapture.cancel()
        restoreCaptureVolume(TRTCCloud.sharedInstance())
    }

    private func scheduleCaptureRestore(_ cloud: TRTCCloud) {
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.restoreCaptureVolume(cloud)
        }
        restoreCapture = task
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300), execute: task)
    }

    private func restoreCaptureVolume(_ cloud: TRTCCloud) {
        let volume = captureVolume
        let roomVolume = pendingRoomVolume
        captureVolume = nil
        pendingRoomVolume = nil
        restoreCapture = nil
        if let roomVolume {
            DeviceStore.shared.setCaptureVolume(volume: roomVolume)
        } else if let volume, cloud.getAudioCaptureVolume() == 0 {
            cloud.setAudioCaptureVolume(volume)
        }
    }
}
