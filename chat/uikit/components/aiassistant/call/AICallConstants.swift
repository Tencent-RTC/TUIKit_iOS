import Foundation

enum AICallConstants {
    static let thinkingTimeoutMs = 30000
    static let speakingStallTimeoutMs = 10000
    static let asrStartTimeoutMs = 8000
    static let minBargeInTextLength = 2
    static let maxAbandonedMessageIDs = 16
    static let audioLevelFullScale = 3000.0
    static let asrServiceUnavailableCode: Int32 = 140008

    static let asrLanguage = "zh"
}
