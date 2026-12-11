import AVFAudio
import AVFoundation
import AtomicXCore
import Foundation
#if canImport(TXLiteAVSDK_TRTC)
import TXLiteAVSDK_TRTC
#elseif canImport(TXLiteAVSDK_Professional)
import TXLiteAVSDK_Professional
#endif

final class Ringtone: NSObject, AVAudioPlayerDelegate {

    static let shared = Ringtone()

    private static let dialToneID: Int32 = 48
    private static let backgroundModesKey = "UIBackgroundModes"

    private var player: AVAudioPlayer?
    private var loop = true
    private var needPlayRingtone = false

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appDidBecomeActive),
                                               name: UIScene.didActivateNotification,
                                               object: nil)
    }

    func startDialTone() {
        let mediaType = CallStore.shared.state.value.activeCall.mediaType
        let audioRoute: AudioRoute = mediaType == .audio ? .earpiece : .speakerphone
        DeviceStore.shared.setAudioRoute(audioRoute)
        guard let path = CallKitResources.audioPath("phone_dialing.m4a") else { return }

        let param = TXAudioMusicParam()
        param.id = Self.dialToneID
        param.isShortFile = true
        param.path = path
        let manager = TRTCCloud.sharedInstance().getAudioEffectManager()
        manager.startPlayMusic(param, onStart: nil, onProgress: nil)
        manager.setMusicPlayoutVolume(Self.dialToneID, volume: 100)
    }

    func startRinging() {
        guard UIApplication.shared.applicationState == .background else {
            playRingtone()
            return
        }
        let modes = Bundle.main.object(forInfoDictionaryKey: Self.backgroundModesKey) as? [String] ?? []
        guard !modes.contains("voip") else {
            CallKitLog.info("Ringtone skipped for background incoming call with VoIP enabled")
            return
        }
        needPlayRingtone = true
    }

    func stopAll() {
        setAudioSession(category: .playAndRecord)
        if CallStore.shared.state.value.selfInfo.id == CallStore.shared.state.value.activeCall.inviterId {
            stopDialTone()
            return
        }
        stopSystemPlayer()
        needPlayRingtone = false
    }

    @objc private func appDidBecomeActive() {
        guard needPlayRingtone else { return }
        playRingtone()
        needPlayRingtone = false
    }

    private func playRingtone() {
        guard player?.isPlaying != true else { return }
        guard !CallKitConfig.shared.enableMuteMode,
              let builtInPath = CallKitResources.audioPath("phone_ringing.mp3") else { return }
        let customPath = CallKitConfig.shared.callingBellPath
        let path = customPath.isEmpty ? builtInPath : customPath
        playSystemPlayer(url: URL(fileURLWithPath: path), fallbackURL: URL(fileURLWithPath: builtInPath))
    }

    private func stopDialTone() {
        TRTCCloud.sharedInstance().getAudioEffectManager().stopPlayMusic(Self.dialToneID)
    }

    private func playSystemPlayer(url: URL, fallbackURL: URL? = nil) {
        if let player {
            stopSystemPlayer()
        }
        setAudioSessionForRingtone()
        do {
            player = try AVAudioPlayer(contentsOf: url)
        } catch {
            CallKitLog.error("Ringtone play failed: \(url.path), error=\(error.localizedDescription)")
            if let fallbackURL, fallbackURL != url {
                playSystemPlayer(url: fallbackURL)
            }
            return
        }
        guard player?.prepareToPlay() == true else { return }
        player?.delegate = self
        player?.play()
    }

    private func stopSystemPlayer() {
        player?.stop()
        player = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        if loop {
            player.play()
        } else {
            stopSystemPlayer()
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        guard error != nil else { return }
        stopSystemPlayer()
    }

    private func setAudioSession(category: AVAudioSession.Category) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(category, options: [.allowBluetooth, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            CallKitLog.error("Ringtone audio session setup failed: \(error.localizedDescription)")
        }
    }

    private func setAudioSessionForRingtone() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, options: [.allowBluetooth, .allowBluetoothA2DP])
            try session.overrideOutputAudioPort(.speaker)
            try session.setActive(true)
        } catch {
            CallKitLog.error("Ringtone audio session setup failed: \(error.localizedDescription)")
        }
    }
}
