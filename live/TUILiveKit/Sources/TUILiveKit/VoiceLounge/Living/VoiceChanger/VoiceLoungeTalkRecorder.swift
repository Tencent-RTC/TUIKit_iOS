import Foundation
import TXLiteAVSDK_Professional

/// 监听变声后的 PCM。录音、补尾和本机回放期间都清零上行帧，不停止 SDK 的音频处理链路。
final class VoiceLoungeTalkRecorder: NSObject {
    static let maxDurationMs = 10_000
    private static let defaultSampleRate = 48_000
    private static let defaultChannels = 1
    private static let bytesPerSample = 2
    private static let levelFrames = 3
    private static let endPaddingMs = 300
    // 本机试说专用；不占用房间背景音乐的 ID。
    private static let previewMusicID: Int32 = 0x56435052
    // 仅主线程读写。旧面板的保护尾音不能卸掉新面板安装的回调。
    private static weak var delegateOwner: VoiceLoungeTalkRecorder?

    private let lock = NSLock()
    private var pcm = Data()
    private var levels: [Float] = []
    private var levelSum: Float = 0
    private var levelCount = 0
    private var recording = false
    private var limitNotified = false
    private var captureID: UUID?
    private var sampleRate = defaultSampleRate
    private var channels = defaultChannels

    // 只有主线程读写手势及播放回调。
    private var onReachLimit: (() -> Void)?
    private var onLevel: ((Float) -> Void)?
    private var pendingFinish: DispatchWorkItem?
    private var pendingRelease: DispatchWorkItem?
    private var playbackTimeout: DispatchWorkItem?
    private var playbackID: UUID?
    private var playbackURL: URL?

    /// 安装可写保护，之后收到的上行帧全部清零，不等待首帧才开始切换音色。
    func silenceUplink() -> Bool {
        if let owner = Self.delegateOwner, owner !== self { return false }
        let format = TRTCAudioFrameDelegateFormat()
        if let rate = TRTCAudioSampleRate(rawValue: Self.defaultSampleRate) { format.sampleRate = rate }
        format.channels = Int32(Self.defaultChannels)
        format.samplesPerCall = Int32(Self.defaultSampleRate / 50)
        format.mode = .readWrite
        let cloud = TRTCCloud.sharedInstance()
        let ret = cloud.setLocalProcessedAudioFrameDelegateFormat(format)
        guard ret == 0 else {
            LiveKitLog.info("[VoiceLoungeTalkRecorder] processed audio format failed: \(ret)")
            return false
        }
        pendingRelease?.cancel()
        pendingRelease = nil
        locked { captureID = UUID() }
        Self.delegateOwner = self
        cloud.setAudioFrameDelegate(self)
        return true
    }

    func start(onLevel: @escaping (Float) -> Void, onReachLimit: @escaping () -> Void) {
        self.onLevel = onLevel
        self.onReachLimit = onReachLimit
        locked {
            guard captureID != nil else { return }
            sampleRate = Self.defaultSampleRate
            channels = Self.defaultChannels
            levelSum = 0
            levelCount = 0
            limitNotified = false
            recording = true
        }
    }

    /// 再录一小段 AI 处理尾音。回调后仍继续清零上行，直到试听彻底结束。
    func finishRecording(tailMs: Int, onDone: @escaping (Int) -> Void) {
        pendingFinish?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingFinish = nil
            let duration = self.locked {
                self.recording = false
                return self.pcm.count * 1000 / self.bytesPerSecond()
            }
            onDone(duration)
        }
        pendingFinish = task
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(tailMs), execute: task)
    }

    func durationMs() -> Int { locked { pcm.count * 1000 / bytesPerSecond() } }

    func recordedLevels() -> [Float] { locked { levels } }

    /// 使用 TRTC 本机播放，不向远端发布。每段使用独立临时文件和回调代次。
    func play(durationMs: Int, onProgress: @escaping (CGFloat, Int) -> Void, onFinish: @escaping () -> Void) -> Bool {
        stopPlayback()
        guard let wav = makeWav() else { return false }
        let generation = UUID()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-preview-\(generation).wav")
        do { try wav.write(to: url, options: [.atomic, .completeFileProtection]) } catch {
            try? FileManager.default.removeItem(at: url)
            LiveKitLog.info("[VoiceLoungeTalkRecorder] could not write voice preview WAV")
            return false
        }

        playbackID = generation
        playbackURL = url
        let finish: () -> Void = { [weak self] in
            guard let self, self.playbackID == generation else { return }
            self.stopPlayback()
            onFinish()
        }
        // 若底层不回调，不无限期屏蔽房间上行。
        let timeout = DispatchWorkItem(block: finish)
        playbackTimeout = timeout
        DispatchQueue.main.asyncAfter(
            deadline: .now() + .milliseconds(durationMs + Self.endPaddingMs + 5_000), execute: timeout)

        let param = TXAudioMusicParam()
        param.id = Self.previewMusicID
        param.path = url.path
        param.publish = false
        TRTCCloud.sharedInstance().getAudioEffectManager().startPlayMusic(
            param, onStart: { code in if code != 0 { DispatchQueue.main.async(execute: finish) } },
            onProgress: { [weak self] elapsed, duration in
                DispatchQueue.main.async {
                    guard let self, self.playbackID == generation, duration > 0 else { return }
                    onProgress(min(1, max(0, CGFloat(elapsed) / CGFloat(duration))), Int(clamping: elapsed))
                }
            }, onComplete: { _ in DispatchQueue.main.async(execute: finish) })
        return true
    }

    func stopPlayback() {
        playbackTimeout?.cancel()
        playbackTimeout = nil
        guard playbackID != nil else { return }
        playbackID = nil
        TRTCCloud.sharedInstance().getAudioEffectManager().stopPlayMusic(Self.previewMusicID)
        if let playbackURL { try? FileManager.default.removeItem(at: playbackURL) }
        playbackURL = nil
    }

    /// 停回放、丢弃录音，但可短暂保留上行保护，防止外放回采和变声尾帧泄漏。
    func release(after drainMs: Int = 0) {
        pendingFinish?.cancel()
        pendingFinish = nil
        pendingRelease?.cancel()
        pendingRelease = nil
        stopPlayback()
        onReachLimit = nil
        onLevel = nil
        let generation = locked {
            recording = false
            pcm.removeAll()
            levels.removeAll()
            return captureID
        }
        guard let generation else { return }
        if drainMs <= 0 {
            detach(generation)
        } else {
            let task = DispatchWorkItem { [weak self] in self?.detach(generation) }
            pendingRelease = task
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(drainMs), execute: task)
        }
    }

    private func detach(_ generation: UUID) {
        guard locked({ captureID == generation }) else { return }
        if Self.delegateOwner === self {
            TRTCCloud.sharedInstance().setAudioFrameDelegate(nil)
            Self.delegateOwner = nil
        }
        locked { captureID = nil }
        pendingRelease = nil
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private func bytesPerSecond() -> Int { max(1, sampleRate * channels * Self.bytesPerSample) }

    /// SDK 返回可写内存。先复制 PCM，再在 SDK 原始帧内清零；不要让 Swift Data 的桥接产生副本。
    private func handle(_ frame: TRTCAudioFrame) {
        guard let raw = frame.value(forKey: "data") as? NSData, raw.length > 0 else { return }
        var level: Float?
        var reachLimit = false
        let generation = locked { () -> UUID? in
            guard let captureID else { return nil }
            if recording {
                if frame.sampleRate.rawValue > 0 { sampleRate = frame.sampleRate.rawValue }
                if frame.channels > 0 { channels = Int(frame.channels) }
                let limitBytes = bytesPerSecond() * Self.maxDurationMs / 1000
                let room = limitBytes - pcm.count
                if room > 0 { pcm.append(raw.bytes.assumingMemoryBound(to: UInt8.self), count: min(room, raw.length)) }
                levelSum += Self.frameLevel(raw)
                levelCount += 1
                if levelCount >= Self.levelFrames {
                    let value = levelSum / Float(levelCount)
                    levels.append(value)
                    level = value
                    levelSum = 0
                    levelCount = 0
                }
                if pcm.count >= limitBytes, !limitNotified {
                    limitNotified = true
                    reachLimit = true
                }
            }
            memset(UnsafeMutableRawPointer(mutating: raw.bytes), 0, raw.length)
            return captureID
        }
        guard let generation, level != nil || reachLimit else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.locked({ self.captureID == generation }) else { return }
            if let level { self.onLevel?(level) }
            if reachLimit { self.onReachLimit?() }
        }
    }

    /// 16bit PCM 一帧的音量，按 -50dB~-10dB 映射到 0~1。
    private static func frameLevel(_ data: NSData) -> Float {
        let samples = data.length / bytesPerSample
        guard samples > 0 else { return 0 }
        let ptr = data.bytes.bindMemory(to: Int16.self, capacity: samples)
        var sum: Double = 0
        for i in 0..<samples {
            let v = Double(ptr[i])
            sum += v * v
        }
        let rms = (sum / Double(samples)).squareRoot()
        guard rms >= 1 else { return 0 }
        let db = 20 * log10(rms / Double(Int16.max))
        return Float(min(1, max(0, (db + 50) / 40)))
    }

    private func makeWav() -> Data? {
        let (data, rate, ch) = locked { (pcm, sampleRate, channels) }
        guard !data.isEmpty else { return nil }
        let byteRate = rate * ch * Self.bytesPerSample
        // 末尾补一段静音：避免播放器吞掉最后一小段音频。
        let padding = Data(count: byteRate * Self.endPaddingMs / 1000)
        let dataSize = data.count + padding.count
        var header = Data()
        func put(_ s: String) { header.append(contentsOf: Array(s.utf8)) }
        func put32(_ v: Int) {
            var x = UInt32(v).littleEndian
            header.append(Data(bytes: &x, count: 4))
        }
        func put16(_ v: Int) {
            var x = UInt16(v).littleEndian
            header.append(Data(bytes: &x, count: 2))
        }
        put("RIFF")
        put32(36 + dataSize)
        put("WAVE")
        put("fmt ")
        put32(16)
        put16(1)
        put16(ch)
        put32(rate)
        put32(byteRate)
        put16(ch * Self.bytesPerSample)
        put16(Self.bytesPerSample * 8)
        put("data")
        put32(dataSize)
        return header + data + padding
    }
}

extension VoiceLoungeTalkRecorder: TRTCAudioFrameDelegate {
    func onLocalProcessedAudioFrame(_ frame: TRTCAudioFrame) { handle(frame) }
}
