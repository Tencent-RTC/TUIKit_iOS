import UIKit

struct BarrageEmoji: Equatable {
    let token: String
    let assetName: String

    static let all: [BarrageEmoji] = [
        BarrageEmoji(token: "[TUIEmoji_Smile]", assetName: "live_barrage_emoji_0"),
        BarrageEmoji(token: "[TUIEmoji_Expect]", assetName: "live_barrage_emoji_1"),
        BarrageEmoji(token: "[TUIEmoji_Blink]", assetName: "live_barrage_emoji_2"),
        BarrageEmoji(token: "[TUIEmoji_Guffaw]", assetName: "live_barrage_emoji_3"),
        BarrageEmoji(token: "[TUIEmoji_KindSmile]", assetName: "live_barrage_emoji_4"),
        BarrageEmoji(token: "[TUIEmoji_Haha]", assetName: "live_barrage_emoji_5"),
        BarrageEmoji(token: "[TUIEmoji_Cheerful]", assetName: "live_barrage_emoji_6"),
        BarrageEmoji(token: "[TUIEmoji_Speechless]", assetName: "live_barrage_emoji_7"),
        BarrageEmoji(token: "[TUIEmoji_Amazed]", assetName: "live_barrage_emoji_8"),
        BarrageEmoji(token: "[TUIEmoji_Sorrow]", assetName: "live_barrage_emoji_9"),
        BarrageEmoji(token: "[TUIEmoji_Complacent]", assetName: "live_barrage_emoji_10"),
        BarrageEmoji(token: "[TUIEmoji_Silly]", assetName: "live_barrage_emoji_11"),
        BarrageEmoji(token: "[TUIEmoji_Lustful]", assetName: "live_barrage_emoji_12"),
        BarrageEmoji(token: "[TUIEmoji_Giggle]", assetName: "live_barrage_emoji_13"),
        BarrageEmoji(token: "[TUIEmoji_Kiss]", assetName: "live_barrage_emoji_14"),
        BarrageEmoji(token: "[TUIEmoji_Wail]", assetName: "live_barrage_emoji_15"),
        BarrageEmoji(token: "[TUIEmoji_TearsLaugh]", assetName: "live_barrage_emoji_16"),
        BarrageEmoji(token: "[TUIEmoji_Trapped]", assetName: "live_barrage_emoji_17"),
        BarrageEmoji(token: "[TUIEmoji_Mask]", assetName: "live_barrage_emoji_18"),
        BarrageEmoji(token: "[TUIEmoji_Fear]", assetName: "live_barrage_emoji_19"),
        BarrageEmoji(token: "[TUIEmoji_BareTeeth]", assetName: "live_barrage_emoji_20"),
        BarrageEmoji(token: "[TUIEmoji_FlareUp]", assetName: "live_barrage_emoji_21"),
        BarrageEmoji(token: "[TUIEmoji_Yawn]", assetName: "live_barrage_emoji_22"),
        BarrageEmoji(token: "[TUIEmoji_Tact]", assetName: "live_barrage_emoji_23"),
        BarrageEmoji(token: "[TUIEmoji_Stareyes]", assetName: "live_barrage_emoji_24"),
        BarrageEmoji(token: "[TUIEmoji_ShutUp]", assetName: "live_barrage_emoji_25"),
        BarrageEmoji(token: "[TUIEmoji_Sigh]", assetName: "live_barrage_emoji_26"),
        BarrageEmoji(token: "[TUIEmoji_Hehe]", assetName: "live_barrage_emoji_27"),
        BarrageEmoji(token: "[TUIEmoji_Silent]", assetName: "live_barrage_emoji_28"),
        BarrageEmoji(token: "[TUIEmoji_Surprised]", assetName: "live_barrage_emoji_29"),
        BarrageEmoji(token: "[TUIEmoji_Askance]", assetName: "live_barrage_emoji_30"),
        BarrageEmoji(token: "[TUIEmoji_Ok]", assetName: "live_barrage_emoji_31"),
        BarrageEmoji(token: "[TUIEmoji_Shit]", assetName: "live_barrage_emoji_32"),
        BarrageEmoji(token: "[TUIEmoji_Monster]", assetName: "live_barrage_emoji_33"),
        BarrageEmoji(token: "[TUIEmoji_Daemon]", assetName: "live_barrage_emoji_34"),
        BarrageEmoji(token: "[TUIEmoji_Rage]", assetName: "live_barrage_emoji_35"),
        BarrageEmoji(token: "[TUIEmoji_Fool]", assetName: "live_barrage_emoji_36"),
        BarrageEmoji(token: "[TUIEmoji_Pig]", assetName: "live_barrage_emoji_37"),
        BarrageEmoji(token: "[TUIEmoji_Cow]", assetName: "live_barrage_emoji_38"),
        BarrageEmoji(token: "[TUIEmoji_Ai]", assetName: "live_barrage_emoji_39"),
        BarrageEmoji(token: "[TUIEmoji_Skull]", assetName: "live_barrage_emoji_40"),
        BarrageEmoji(token: "[TUIEmoji_Bombs]", assetName: "live_barrage_emoji_41"),
        BarrageEmoji(token: "[TUIEmoji_Coffee]", assetName: "live_barrage_emoji_42"),
        BarrageEmoji(token: "[TUIEmoji_Cake]", assetName: "live_barrage_emoji_43"),
        BarrageEmoji(token: "[TUIEmoji_Beer]", assetName: "live_barrage_emoji_44"),
        BarrageEmoji(token: "[TUIEmoji_Flower]", assetName: "live_barrage_emoji_45"),
        BarrageEmoji(token: "[TUIEmoji_Watermelon]", assetName: "live_barrage_emoji_46"),
        BarrageEmoji(token: "[TUIEmoji_Rich]", assetName: "live_barrage_emoji_47"),
        BarrageEmoji(token: "[TUIEmoji_Heart]", assetName: "live_barrage_emoji_48"),
        BarrageEmoji(token: "[TUIEmoji_Moon]", assetName: "live_barrage_emoji_49"),
        BarrageEmoji(token: "[TUIEmoji_Sun]", assetName: "live_barrage_emoji_50"),
        BarrageEmoji(token: "[TUIEmoji_Star]", assetName: "live_barrage_emoji_51"),
        BarrageEmoji(token: "[TUIEmoji_RedPacket]", assetName: "live_barrage_emoji_52"),
        BarrageEmoji(token: "[TUIEmoji_Celebrate]", assetName: "live_barrage_emoji_53"),
        BarrageEmoji(token: "[TUIEmoji_Bless]", assetName: "live_barrage_emoji_54"),
        BarrageEmoji(token: "[TUIEmoji_Fortune]", assetName: "live_barrage_emoji_55"),
        BarrageEmoji(token: "[TUIEmoji_Convinced]", assetName: "live_barrage_emoji_56"),
        BarrageEmoji(token: "[TUIEmoji_Prohibit]", assetName: "live_barrage_emoji_57"),
        BarrageEmoji(token: "[TUIEmoji_666]", assetName: "live_barrage_emoji_58"),
        BarrageEmoji(token: "[TUIEmoji_857]", assetName: "live_barrage_emoji_59"),
        BarrageEmoji(token: "[TUIEmoji_Knife]", assetName: "live_barrage_emoji_60"),
        BarrageEmoji(token: "[TUIEmoji_Like]", assetName: "live_barrage_emoji_61"),
    ]

    /// Inline icons for VoiceLounge local notices. Render-only; not offered in the emoji panel.
    static let notices: [BarrageEmoji] = [
        BarrageEmoji(token: "[TUIEmoji_Announce]", assetName: "live_barrage_emoji_62"),
        BarrageEmoji(token: "[TUIEmoji_Topic]", assetName: "live_barrage_emoji_63"),
    ]
}

enum BarrageEmojiConverter {
    private enum Segment {
        case text(String)
        case emoji(BarrageEmoji)
    }

    private static let emojiByToken = Dictionary(
        (BarrageEmoji.all + BarrageEmoji.notices).map { ($0.token, $0) }, uniquingKeysWith: { first, _ in first })

    static func makeAttachment(for emoji: BarrageEmoji, font: UIFont) -> NSAttributedString? {
        guard let image = LiveKitResources.image(named: emoji.assetName) else { return nil }
        return NSAttributedString(attachment: makeAttachment(for: emoji, image: image, font: font))
    }

    static func serialize(_ attributedText: NSAttributedString) -> String {
        var replacements: [(range: NSRange, token: String)] = []
        attributedText.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attributedText.length)) {
            value, range, _ in
            guard let attachment = value as? BarrageEmojiAttachment else { return }
            replacements.append((range, attachment.token))
        }
        let result = NSMutableAttributedString(attributedString: attributedText)
        for replacement in replacements.reversed() {
            result.replaceCharacters(in: replacement.range, with: replacement.token)
        }
        return result.string
    }

    static func parse(_ text: String, font: UIFont, textColor: UIColor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for segment in segments(in: text) {
            switch segment {
            case .text(let value):
                result.append(
                    NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: textColor]))
            case .emoji(let emoji):
                if let image = LiveKitResources.image(named: emoji.assetName) {
                    result.append(NSAttributedString(attachment: makeAttachment(for: emoji, image: image, font: font)))
                } else {
                    result.append(
                        NSAttributedString(string: emoji.token, attributes: [.font: font, .foregroundColor: textColor]))
                }
            }
        }
        return result
    }

    static func visibleLength(_ text: String) -> Int {
        segments(in: text).reduce(0) { count, segment in
            switch segment {
            case .text(let value): count + value.count
            case .emoji: count + 1
            }
        }
    }

    static func visiblePrefix(_ text: String, limit: Int) -> String {
        guard limit > 0 else { return "" }
        var parts: [String] = []
        var count = 0
        for segment in segments(in: text) {
            switch segment {
            case .text(let value):
                let remaining = limit - count
                guard remaining > 0 else { return parts.joined() }
                if value.count <= remaining {
                    parts.append(value)
                    count += value.count
                } else {
                    parts.append(String(value.prefix(remaining)))
                    return parts.joined()
                }
            case .emoji(let emoji):
                guard count < limit else { return parts.joined() }
                parts.append(emoji.token)
                count += 1
            }
        }
        return parts.joined()
    }

    private static func segments(in text: String) -> [Segment] {
        var result: [Segment] = []
        var current = text.startIndex
        while current < text.endIndex {
            guard let opening = text[current...].firstIndex(of: "[") else {
                appendText(text[current...], to: &result)
                break
            }
            appendText(text[current..<opening], to: &result)
            guard let closing = text[opening...].firstIndex(of: "]") else {
                appendText(text[opening...], to: &result)
                break
            }
            let token = String(text[opening...closing])
            if let emoji = emojiByToken[token] {
                result.append(.emoji(emoji))
            } else {
                appendText(text[opening...closing], to: &result)
            }
            current = text.index(after: closing)
        }
        return result
    }

    private static func appendText(_ text: Substring, to result: inout [Segment]) {
        guard !text.isEmpty else { return }
        result.append(.text(String(text)))
    }

    private static func makeAttachment(for emoji: BarrageEmoji, image: UIImage, font: UIFont) -> BarrageEmojiAttachment
    {
        let attachment = BarrageEmojiAttachment(token: emoji.token)
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: font.descender, width: font.lineHeight, height: font.lineHeight)
        return attachment
    }
}

@objc(TUILiveKitBarrageEmojiAttachment) private final class BarrageEmojiAttachment: NSTextAttachment {
    private static let tokenKey = "BarrageEmojiAttachment.token"
    override class var supportsSecureCoding: Bool { true }

    private(set) var token = ""

    init(token: String) {
        self.token = token
        super.init(data: nil, ofType: nil)
    }

    override init(data: Data?, ofType type: String?) { super.init(data: data, ofType: type) }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        guard let value = coder.decodeObject(of: NSString.self, forKey: Self.tokenKey) else { return nil }
        token = value as String
    }

    override func encode(with coder: NSCoder) {
        super.encode(with: coder)
        coder.encode(token, forKey: Self.tokenKey)
    }
}
