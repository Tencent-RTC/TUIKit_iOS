import Foundation

internal final class TtsStreamAudioWorker {
    private static let maximumQueuedBytes = 4 * 1024 * 1024
    private static let maximumQueuedResponses = 1024
    private static let maximumBufferedMilliseconds = 300000
    private let queue = DispatchQueue(label: "io.trtc.chat.tts.decode", qos: .userInitiated)
    private let gate = NSLock()
    private var active = true
    private var queuedBytes = 0
    private var queuedResponses = 0
    private var decodedSamples = 0
    private var decoder: TtsOpusDecoder?
    private var player: TtsAudioPlayback?
    private let onDecoded: (Int, Bool) -> Void
    private let onFinished: () -> Void
    private let onError: (Int32, String) -> Void

    internal var playedMilliseconds: Int {
        gate.lock()
        defer { gate.unlock() }
        return player?.playedMilliseconds ?? 0
    }

    internal var currentLevel: Float {
        gate.lock()
        defer { gate.unlock() }
        return player?.currentLevel ?? 0
    }

    internal init(onDecoded: @escaping (Int, Bool) -> Void, onFinished: @escaping () -> Void,
                  onError: @escaping (Int32, String) -> Void) {
        self.onDecoded = onDecoded
        self.onFinished = onFinished
        self.onError = onError
        queue.async { [self] in
            decoder = TtsOpusDecoder()
            guard isActive else { return }
            let playback = TtsAudioPlayback(onFinished: onFinished)
            let ready = decoder != nil && playback.start()
            gate.lock()
            guard active else { gate.unlock(); playback.stop(); return }
            player = playback
            gate.unlock()
            if !ready { onError(-2002, "streaming audio playback is unavailable") }
        }
    }

    internal func decode(packets: [Data], isFinished: Bool) -> Bool {
        let bytes = packets.reduce(0) { $0 + $1.count }
        gate.lock()
        guard active, bytes <= Self.maximumQueuedBytes - queuedBytes,
              queuedResponses < Self.maximumQueuedResponses else { gate.unlock(); return false }
        queuedBytes += bytes
        queuedResponses += 1
        gate.unlock()
        queue.async { [self] in
            defer {
                gate.lock()
                queuedBytes -= bytes
                queuedResponses -= 1
                gate.unlock()
            }
            guard let decoder else { return }
            for packet in packets where !packet.isEmpty {
                guard isActive else { return }
                guard let pcm = decoder.decode(packet: packet) else {
                    onError(-2003, "streaming Opus decode failed")
                    return
                }
                guard enqueue(pcm) else { return }
            }
            if isFinished {
                guard isActive else { return }
                guard let tail = decoder.finish() else {
                    onError(-2003, "streaming Opus tail decode failed")
                    return
                }
                guard enqueue(tail) else { return }
            }
            guard isActive else { return }
            onDecoded(decodedSamples, isFinished)
            if isFinished {
                gate.lock()
                if active { player?.markEndOfStream() }
                gate.unlock()
            }
        }
        return true
    }

    internal func cancel() {
        gate.lock()
        active = false
        player?.stop()
        gate.unlock()
        queue.async { [self] in
            decoder = nil
            gate.lock()
            player = nil
            gate.unlock()
        }
    }

    private var isActive: Bool {
        gate.lock()
        defer { gate.unlock() }
        return active
    }

    private func enqueue(_ pcm: [Int16]) -> Bool {
        gate.lock()
        guard active, let player else { gate.unlock(); return false }
        let pending = decodedSamples - player.playedMilliseconds * Int(TtsAudioConstants.sampleRate) / 1000
        let limit = Self.maximumBufferedMilliseconds * Int(TtsAudioConstants.sampleRate) / 1000
        let withinLimit = pcm.count <= limit - max(0, pending)
        let accepted = withinLimit && player.enqueue(pcm)
        if accepted { decodedSamples += pcm.count }
        gate.unlock()
        if !accepted {
            onError(withinLimit ? -2002 : -2004, withinLimit
                    ? "streaming audio buffer could not be scheduled" : "streaming audio playback queue exceeded limit")
        }
        return accepted
    }
}
