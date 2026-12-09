import Foundation
#if canImport(TXLiteAVSDK_TRTC)
import TXLiteAVSDK_TRTC
#elseif canImport(TXLiteAVSDK_Professional)
import TXLiteAVSDK_Professional
#endif

final class Ringtone {

    static let shared = Ringtone()

    private static let dialToneID: Int32 = 48
    private static let ringToneID: Int32 = 49

    private var playingToneID: Int32?
    private var playbackGeneration = 0

    private init() {}

    func startDialTone() {
        CallKitLog.info("Ringtone startDialTone")
        startTone(Self.dialToneID, path: CallKitResources.audioPath("phone_dialing.m4a"))
    }

    func startRinging() {
        CallKitLog.info("Ringtone startRinging")
        guard !CallKitConfig.shared.enableMuteMode else { return }
        let builtInPath = CallKitResources.audioPath("phone_ringing.mp3")
        let customPath = CallKitConfig.shared.callingBellPath
        if customPath.isEmpty {
            startTone(Self.ringToneID, path: builtInPath)
        } else {
            startTone(Self.ringToneID, path: customPath, fallbackPath: builtInPath)
        }
    }

    func stopAll() {
        CallKitLog.info("Ringtone stopAll")
        playbackGeneration += 1
        guard let toneID = playingToneID else { return }
        playingToneID = nil
        TRTCCloud.sharedInstance().getAudioEffectManager().stopPlayMusic(toneID)
    }

    private func startTone(_ toneID: Int32, path: String?, fallbackPath: String? = nil) {
        guard playingToneID != toneID, let path, !path.isEmpty else { return }
        stopAll()
        playbackGeneration += 1
        let generation = playbackGeneration
        playingToneID = toneID
        let manager = TRTCCloud.sharedInstance().getAudioEffectManager()
        manager.setMusicPlayoutVolume(toneID, volume: 100)
        let param = TXAudioMusicParam()
        param.id = toneID
        param.path = path
        param.publish = false
        param.isShortFile = true
        param.loopCount = Int(Int32.max)
        manager.startPlayMusic(param, onStart: { [weak self] errCode in
            guard errCode != 0 else { return }
            DispatchQueue.main.async {
                guard let self, self.playbackGeneration == generation else { return }
                self.playingToneID = nil
                if let fallbackPath {
                    self.startTone(toneID, path: fallbackPath)
                }
            }
        }, onProgress: nil, onComplete: nil)
    }
}
