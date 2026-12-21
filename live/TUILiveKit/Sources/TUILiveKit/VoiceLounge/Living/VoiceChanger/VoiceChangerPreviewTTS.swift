import AVFoundation

/// 变声玩法「试听 / 试说」本地发声（⚠️ 纯演示）。
/// 用系统 `AVSpeechSynthesizer` 朗读角色台词，并把音调 · 厚薄映射到 pitch ·
/// rate 上模拟不同声线；没有真实变声链路，只让 Demo 能出声。
enum VoiceChangerPreviewTTS {
    private static let synthesizer = AVSpeechSynthesizer()

    /// - Parameters:
    ///   - pitch: 音调半音（-12...12），正值更尖、负值更沉。
    ///   - formant: 厚薄（-1...1），越厚语速越慢。
    static func speak(_ text: String, pitch: Double = 0, formant: Double = 0) {
        stop()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.pitchMultiplier = Float((1 + pitch / 12 * 0.9)).clamped(0.5, 2.0)
        utterance.rate = Float(AVSpeechUtteranceDefaultSpeechRate) * Float(1 - formant * 0.2).clamped(0.6, 1.4)
        synthesizer.speak(utterance)
    }

    static func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }
}

private extension Float {
    func clamped(_ lower: Float, _ upper: Float) -> Float { Swift.min(upper, Swift.max(lower, self)) }
}
