import Foundation
import UIKit
import SnapKit
import AtomicXCore

final class MessageTextContentView: UIView, MessageContentView, MessageBubbleMaxWidthUpdatable {
    private static let horizontalInset = MetricsScheme.chatBubblePaddingH

    private static let verticalInset = MetricsScheme.chatBubblePaddingV

    // Design body text: 17pt with a 24pt line box (141%).
    private static let lineHeight: CGFloat = 24

    // 参照微信：气泡内表情与汉字基本等大、相邻几乎紧挨，一行能放更多表情；行高沿用正文 24pt
    private static let inlineEmojiSize: CGFloat = MetricsScheme.inlineEmojiSize

    private static func paragraphStyle(font: UIFont) -> (NSParagraphStyle, CGFloat) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .natural
        let target = max(lineHeight, font.lineHeight)
        paragraph.minimumLineHeight = target
        paragraph.maximumLineHeight = target
        return (paragraph, (target - font.lineHeight) / 4)
    }

    private var maxBubbleWidth: CGFloat = UIScreen.main.bounds.width * ChatMessageListConfig.defaultBubbleMaxWidthRatio

    private var maxWidthConstraint: Constraint?

    private let textLabel = UILabel()

    // MARK: - Init

    init() {
        super.init(frame: .zero)
        constructViewHierarchy()
        activateConstraints()
        setupViewStyle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - MessageContentView

    func bind(message: MessageInfo, context: MessageContentContext) {
        maxBubbleWidth = UIScreen.main.bounds.width * context.config._bubbleMaxWidthRatio
        textLabel.preferredMaxLayoutWidth = max(0, maxBubbleWidth - Self.horizontalInset * 2)
        let text = Self.currentText(from: message)
        applyText(text, isSelf: context.isSelf, isLeft: context.isLeft)
    }

    func updateMaxBubbleWidth(_ maxWidth: CGFloat) {
        let clamped = max(Self.horizontalInset * 2, maxWidth)
        guard abs(maxBubbleWidth - clamped) > 0.5 else { return }
        maxBubbleWidth = clamped
        let maxTextWidth = max(0, clamped - Self.horizontalInset * 2)
        textLabel.preferredMaxLayoutWidth = maxTextWidth
        maxWidthConstraint?.update(offset: maxTextWidth)
    }

    // MARK: - Private

    private func constructViewHierarchy() {
        addSubview(textLabel)
    }

    private func activateConstraints() {
        textLabel.snp.makeConstraints { make in
            make.top.bottom.equalToSuperview().inset(Self.verticalInset)
            make.leading.equalToSuperview().offset(Self.horizontalInset)
            make.trailing.lessThanOrEqualToSuperview().offset(-Self.horizontalInset)
            maxWidthConstraint = make.width.lessThanOrEqualTo(maxBubbleWidth - Self.horizontalInset * 2).constraint
        }
    }

    private func setupViewStyle() {
        textLabel.numberOfLines = 0
        textLabel.font = FontScheme.fontBody
        textLabel.textAlignment = .natural
        textLabel.preferredMaxLayoutWidth = maxBubbleWidth - Self.horizontalInset * 2
    }

    private static func currentText(from message: MessageInfo) -> String {
        if case .text(let payload) = message.messagePayload {
            return payload.text
        }
        return ""
    }

    private func applyText(_ text: String, isSelf: Bool, isLeft: Bool) {
        let textColor = isSelf ? TUIChatKitTheme.colors.textColorAntiPrimary : TUIChatKitTheme.colors.textColorPrimary
        textLabel.textAlignment = .natural
        if text.contains("[TUIEmoji_") {
            textLabel.attributedText = emojiAttributedString(from: text, textColor: textColor)
        } else {
            textLabel.attributedText = plainAttributedString(from: text, textColor: textColor)
        }
        applyLabelPosition(isLeft: isLeft)
    }

    private func plainAttributedString(from text: String, textColor: UIColor) -> NSAttributedString {
        let font = FontScheme.fontBody
        let (paragraph, baselineOffset) = Self.paragraphStyle(font: font)
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paragraph,
            .baselineOffset: baselineOffset
        ])
    }

    private func applyLabelPosition(isLeft: Bool) {
        textLabel.snp.remakeConstraints { make in
            make.top.bottom.equalToSuperview().inset(Self.verticalInset)
            maxWidthConstraint = make.width.lessThanOrEqualTo(maxBubbleWidth - Self.horizontalInset * 2).constraint
            if isLeft {
                make.leading.equalToSuperview().offset(Self.horizontalInset)
                make.trailing.lessThanOrEqualToSuperview().offset(-Self.horizontalInset)
            } else {
                make.trailing.equalToSuperview().offset(-Self.horizontalInset)
                make.leading.greaterThanOrEqualToSuperview().offset(Self.horizontalInset)
            }
        }
    }

    private func emojiAttributedString(from text: String, textColor: UIColor) -> NSAttributedString {
        let source = EmojiManager.shared.createAttributedStringFromEmojiCodes(from: text)
        let mutable = NSMutableAttributedString(attributedString: source)
        EmojiManager.shared.applyInlineEmojiLayout(
            to: mutable,
            font: FontScheme.fontBody,
            textColor: textColor,
            emojiSize: Self.inlineEmojiSize,
            lineHeight: Self.lineHeight
        )
        return mutable
    }
}
