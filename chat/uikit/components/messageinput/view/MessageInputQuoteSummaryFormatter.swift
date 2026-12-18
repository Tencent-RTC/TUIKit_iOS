import Foundation
import AtomicXCore

enum MessageInputQuoteSummaryFormatter {

    static func format(message: MessageInfo) -> String {
        guard let payload = message.messagePayload else {
            return ""
        }
        switch payload {
        case .text(let textPayload):
            return textPayload.text
        case .image:
            return LocalizedChatString("MessageTypeImage")
        case .video:
            return LocalizedChatString("MessageTypeVideo")
        case .audio(let audioPayload):
            let voiceLabel = LocalizedChatString("MessageTypeVoice")
            let duration = audioPayload.audioDuration
            return duration > 0 ? "\(voiceLabel) \(duration)\"" : voiceLabel
        case .file(let filePayload):
            let filePrefix = LocalizedChatString("MessageTypeFile")
            if let fileName = filePayload.fileName, !fileName.isEmpty {
                return "\(filePrefix) \(fileName)"
            }
            return filePrefix
        case .merged:
            return LocalizedChatString("MessageTypeMergedHistory")
        case .face:
            return LocalizedChatString("MessageTypeAnimateEmoji")
        case .custom(let payload):
            if let summary = CustomMessageSummaryRegistry.shared.summary(for: payload), !summary.isEmpty {
                return summary
            }
            return LocalizedChatString("MessageTypeCustom")
        case .tips:
            return ""
        case .stream:
            return LocalizedChatString("MessageTypeCustom")
        }
    }
}
