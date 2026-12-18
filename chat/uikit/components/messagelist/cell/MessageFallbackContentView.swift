import Foundation
import UIKit
import SnapKit
import AtomicXCore

final class MessageFallbackContentView: UIView, MessageContentView, MessageBubbleMaxWidthUpdatable {
    private static let cornerRadius = MetricsScheme.chatBubbleRadius

    private static let horizontalInset = MetricsScheme.chatBubblePaddingH

    private static let verticalInset = MetricsScheme.chatBubblePaddingV

    private var maxBubbleWidth: CGFloat = UIScreen.main.bounds.width * ChatMessageListConfig.defaultBubbleMaxWidthRatio

    private var maxWidthConstraint: Constraint?

    private let kind: MessageContentKind

    private let bubbleView = UIView()

    private let textLabel = UILabel()

    // MARK: - Init

    init(kind: MessageContentKind) {
        self.kind = kind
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
        maxWidthConstraint?.update(offset: maxBubbleWidth)
        textLabel.preferredMaxLayoutWidth = max(0, maxBubbleWidth - Self.horizontalInset * 2)
        textLabel.text = displayText(for: message, context: context)
        applyBubbleStyle(isSelf: message.isSentBySelf)
    }

    func updateMaxBubbleWidth(_ maxWidth: CGFloat) {
        let clamped = max(Self.horizontalInset * 2, maxWidth)
        guard abs(maxBubbleWidth - clamped) > 0.5 else { return }
        maxBubbleWidth = clamped
        maxWidthConstraint?.update(offset: clamped)
        textLabel.preferredMaxLayoutWidth = max(0, clamped - Self.horizontalInset * 2)
    }

    // MARK: - Private

    private func constructViewHierarchy() {
        addSubview(bubbleView)
        bubbleView.addSubview(textLabel)
    }

    private func activateConstraints() {
        bubbleView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
            maxWidthConstraint = make.width.lessThanOrEqualTo(maxBubbleWidth).constraint
        }
        textLabel.snp.makeConstraints { make in
            make.top.bottom.equalToSuperview().inset(Self.verticalInset)
            make.leading.trailing.equalToSuperview().inset(Self.horizontalInset)
        }
    }

    private func setupViewStyle() {
        bubbleView.layer.cornerRadius = Self.cornerRadius
        bubbleView.clipsToBounds = true
        textLabel.numberOfLines = 0
        textLabel.font = FontScheme.fontBody
    }

    private func displayText(for message: MessageInfo, context: MessageContentContext) -> String {
        if message.messagePayload == nil {
            return LocalizedChatString("NoMessageContent")
        }

        if kind == .unsupported {
            return context.config._isShowUnsupportMessage ? LocalizedChatString("MessageUnsupportedType") : ""
        }
        let abstract = MessageDisplayHelper.getMessageAbstract(message)
        if !abstract.isEmpty {
            return abstract
        }
        return context.config._isShowUnsupportMessage ? LocalizedChatString("MessageUnsupportedType") : ""
    }

    private func applyBubbleStyle(isSelf: Bool) {
        let colors = TUIChatKitTheme.colors
        textLabel.textColor = isSelf ? colors.textColorAntiPrimary : colors.textColorPrimary
    }
}
