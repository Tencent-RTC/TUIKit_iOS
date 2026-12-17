import Foundation
import UIKit
import SnapKit
import AtomicXCore

final class MessageReactionBarView: UIView {
    private enum Metric {
        static let chipHorizontalSpacing: CGFloat = 6
        static let chipVerticalSpacing: CGFloat = 6
        static let chipHorizontalPadding: CGFloat = 9
        static let chipVerticalPadding: CGFloat = 5
        static let chipInnerSpacing: CGFloat = 6
        static let chipCornerRadius: CGFloat = 6
        static let chipEmojiSize: CGFloat = 20
        static let chipDividerWidth: CGFloat = 1
        static let chipDividerHeight: CGFloat = 12
        static let chipPressedAlpha: CGFloat = 31.0 / 255.0
        static let minRowWidth: CGFloat = 160
        static let fadeInDuration: TimeInterval = 0.2
        static let emojiClickThrottleInterval: TimeInterval = 0.5
    }

    private struct ReactionRenderItem {
        let reaction: MessageReaction
        let label: String
    }

    private struct MeasuredTextLayout {
        let width: CGFloat
        let height: CGFloat
        let firstLineHeight: CGFloat
        let isMultiLine: Bool
    }

    private final class ReactionEmojiButton: UIControl {
        private let pressedColor: UIColor
        private let onTapAction: (() -> Void)?

        init(
            pressedColor: UIColor,
            cornerRadius: CGFloat,
            maskedCorners: CACornerMask,
            onTap: (() -> Void)?
        ) {
            self.pressedColor = pressedColor
            self.onTapAction = onTap
            super.init(frame: .zero)
            layer.cornerRadius = cornerRadius
            layer.maskedCorners = maskedCorners
            clipsToBounds = true
            isUserInteractionEnabled = onTap != nil
            if onTap != nil {
                addTarget(self, action: #selector(handleTouchUpInside), for: .touchUpInside)
            }
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var isHighlighted: Bool {
            didSet {
                backgroundColor = (isHighlighted && onTapAction != nil) ? pressedColor : .clear
            }
        }

        @objc private func handleTouchUpInside() {
            onTapAction?()
        }
    }

    private static let lrm = "\u{200E}"
    private static let rlm = "\u{200F}"
    private static let wordJoiner = "\u{2060}"
    private static let nameSeparator = ", "

    private static let transparentPlaceholderImage: UIImage = {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1))
        return renderer.image { _ in }
    }()

    private let rowsStack = UIStackView()

    private var lastBoundMsgID: String?

    private var lastRenderSignature = ""

    private var lastStructuralSignature = ""

    private var lastEmojiClickTime: TimeInterval = 0

    private var activeEmojiClickHandler: ((MessageReaction) -> Void)?

    private(set) var contentWidth: CGFloat = 0 {
        didSet {
            if contentWidth != oldValue {
                invalidateIntrinsicContentSize()
            }
        }
    }

    override var intrinsicContentSize: CGSize {
        return CGSize(width: contentWidth, height: UIView.noIntrinsicMetric)
    }

    init() {
        super.init(frame: .zero)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        constructViewHierarchy()
        setupViewStyle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Bind

    func bind(
        message: MessageInfo,
        maxWidth: CGFloat,
        isLeft: Bool = true,
        onEmojiClick: ((MessageReaction) -> Void)? = nil,
        reactionUsersProvider: ((MessageInfo, MessageReaction) -> [UserProfile])? = nil
    ) {
        activeEmojiClickHandler = onEmojiClick
        let displayableReactions = Self.displayableReactions(from: message.reactionList)
        guard !displayableReactions.isEmpty else {
            rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            isHidden = true
            contentWidth = 0
            lastBoundMsgID = message.msgID
            lastRenderSignature = ""
            lastStructuralSignature = ""
            return
        }

        let maxRowWidth = max(maxWidth, Metric.minRowWidth)
        let renderItems: [ReactionRenderItem] = displayableReactions.map { reaction in
            let users = reactionUsersProvider?(message, reaction) ?? reaction.partialUserList
            let label = Self.reactionLabel(reaction, users: users)
            return ReactionRenderItem(reaction: reaction, label: label)
        }

        let isInteractive = onEmojiClick != nil
        let structuralSignature = Self.structuralSignature(displayableReactions)
        let renderSignature = Self.renderSignature(
            items: renderItems,
            maxRowWidth: maxRowWidth,
            isLeft: isLeft,
            isInteractive: isInteractive
        )

        if message.msgID == lastBoundMsgID, renderSignature == lastRenderSignature {
            isHidden = false
            return
        }

        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let shouldFadeIn = !message.msgID.isEmpty
            && message.msgID == lastBoundMsgID
            && structuralSignature != lastStructuralSignature
        lastBoundMsgID = message.msgID
        lastRenderSignature = renderSignature
        lastStructuralSignature = structuralSignature

        isHidden = false
        rowsStack.alignment = isLeft ? .leading : .trailing
        buildRows(items: renderItems, maxRowWidth: maxRowWidth, isInteractive: isInteractive)

        layer.removeAllAnimations()
        if shouldFadeIn {
            alpha = 0
            UIView.animate(withDuration: Metric.fadeInDuration) {
                self.alpha = 1
            }
        } else {
            alpha = 1
        }
    }

    // MARK: - Label

    private func constructViewHierarchy() {
        addSubview(rowsStack)
        rowsStack.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    private func setupViewStyle() {
        rowsStack.axis = .vertical
        rowsStack.spacing = Metric.chipVerticalSpacing
        rowsStack.distribution = .fill
        rowsStack.alignment = .leading
    }

    private func handleEmojiTap(reaction: MessageReaction) {
        guard let handler = activeEmojiClickHandler else { return }
        let now = CACurrentMediaTime()
        guard now - lastEmojiClickTime >= Metric.emojiClickThrottleInterval else { return }
        lastEmojiClickTime = now
        handler(reaction)
    }

    static func displayableReactions(from reactions: [MessageReaction]) -> [MessageReaction] {
        return reactions.filter {
            !$0.reactionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.totalUserCount > 0
        }
    }

    private static func structuralSignature(_ reactions: [MessageReaction]) -> String {
        return reactions.map { "\($0.reactionID):\($0.totalUserCount)" }.joined(separator: "|")
    }

    private static func renderSignature(
        items: [ReactionRenderItem],
        maxRowWidth: CGFloat,
        isLeft: Bool,
        isInteractive: Bool
    ) -> String {
        let itemsPart = items.map { item in
            "\(item.reaction.reactionID):\(item.reaction.totalUserCount):\(item.reaction.reactedByMyself):\(item.label)"
        }.joined(separator: "|")
        return "\(isLeft ? 1 : 0)|\(isInteractive ? 1 : 0)|\(Int(round(maxRowWidth)))|\(itemsPart)"
    }

    private func buildRows(items: [ReactionRenderItem], maxRowWidth: CGFloat, isInteractive: Bool) {
        var currentRow = makeRowStack()
        var currentRowWidth: CGFloat = 0
        var widestRowWidth: CGFloat = 0

        for item in items {
            let built = makeChip(item: item, maxChipWidth: maxRowWidth, isInteractive: isInteractive)
            let chip = built.view
            let chipWidth = built.width

            if !currentRow.arrangedSubviews.isEmpty,
               currentRowWidth + Metric.chipHorizontalSpacing + chipWidth > maxRowWidth {
                rowsStack.addArrangedSubview(currentRow)
                widestRowWidth = max(widestRowWidth, currentRowWidth)
                currentRow = makeRowStack()
                currentRowWidth = 0
            }

            let spacing = currentRow.arrangedSubviews.isEmpty ? 0 : Metric.chipHorizontalSpacing
            currentRow.addArrangedSubview(chip)
            currentRowWidth += spacing + chipWidth
        }

        if !currentRow.arrangedSubviews.isEmpty {
            rowsStack.addArrangedSubview(currentRow)
            widestRowWidth = max(widestRowWidth, currentRowWidth)
        }
        contentWidth = widestRowWidth
    }

    private func makeRowStack() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = Metric.chipHorizontalSpacing
        return row
    }

    private func makeChip(
        item: ReactionRenderItem,
        maxChipWidth: CGFloat,
        isInteractive: Bool
    ) -> (view: UIView, width: CGFloat) {
        let colors = TUIChatKitTheme.colors
        let emojiImage = Self.emojiImage(for: item.reaction.reactionID)
        let labelText = item.label
        let hasLabel = !labelText.isEmpty
        let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft || LanguageHelper.isRTL
        let pressedColor = colors.textColorPrimary.withAlphaComponent(Metric.chipPressedAlpha)

        let chip = UIView()
        chip.backgroundColor = colors.bgColorTagMask
        chip.layer.cornerRadius = Metric.chipCornerRadius

        if let emojiImage = emojiImage, hasLabel {
            let font = FontScheme.fontCaption
            let headerInsetWidth = Metric.chipEmojiSize + Metric.chipInnerSpacing + Metric.chipDividerWidth + Metric.chipInnerSpacing
            let availableTextWidth = max(headerInsetWidth, maxChipWidth - Metric.chipHorizontalPadding * 2)
            let attributedText = Self.makeChipAttributedText(
                label: labelText,
                font: font,
                textColor: colors.textColorSecondary,
                headerInsetWidth: headerInsetWidth,
                isRTL: isRTL
            )
            let measured = Self.measureAttributedText(
                attributedText,
                maxWidth: availableTextWidth,
                minFirstLineHeight: Metric.chipEmojiSize
            )
            let chipWidth = min(maxChipWidth, measured.width + Metric.chipHorizontalPadding * 2)
            let chipHeight = measured.height + Metric.chipVerticalPadding * 2

            let label = UILabel()
            label.numberOfLines = 0
            label.attributedText = attributedText
            label.isUserInteractionEnabled = false
            chip.addSubview(label)
            label.snp.makeConstraints { make in
                make.leading.trailing.equalToSuperview().inset(Metric.chipHorizontalPadding)
                make.top.bottom.equalToSuperview().inset(Metric.chipVerticalPadding)
            }

            let firstLineCenterY = Metric.chipVerticalPadding + measured.firstLineHeight / 2
            let emojiTop = max(0, firstLineCenterY - Metric.chipEmojiSize / 2)
            let dividerTop = max(0, firstLineCenterY - Metric.chipDividerHeight / 2)
            let emojiBoxWidth = Metric.chipHorizontalPadding + Metric.chipEmojiSize + Metric.chipInnerSpacing
            let emojiClickableHeight = measured.isMultiLine
                ? min(chipHeight, Metric.chipVerticalPadding + measured.firstLineHeight)
                : chipHeight

            let divider = UIView()
            divider.backgroundColor = colors.strokeColorModule
            divider.layer.cornerRadius = Metric.chipDividerWidth / 2
            divider.isUserInteractionEnabled = false
            chip.addSubview(divider)
            divider.snp.makeConstraints { make in
                make.leading.equalToSuperview().offset(emojiBoxWidth)
                make.top.equalToSuperview().offset(dividerTop)
                make.width.equalTo(Metric.chipDividerWidth)
                make.height.equalTo(Metric.chipDividerHeight)
            }

            let maskedCorners = Self.emojiButtonCorners(
                hasLabel: true,
                isMultiLine: measured.isMultiLine,
                isRTL: isRTL
            )
            let reaction = item.reaction
            let emojiButton = ReactionEmojiButton(
                pressedColor: pressedColor,
                cornerRadius: Metric.chipCornerRadius,
                maskedCorners: maskedCorners,
                onTap: isInteractive ? { [weak self] in
                    self?.handleEmojiTap(reaction: reaction)
                } : nil
            )
            chip.addSubview(emojiButton)
            emojiButton.snp.makeConstraints { make in
                make.leading.top.equalToSuperview()
                make.width.equalTo(emojiBoxWidth)
                make.height.equalTo(emojiClickableHeight)
            }

            let imageView = UIImageView(image: emojiImage)
            imageView.contentMode = .scaleAspectFit
            imageView.isUserInteractionEnabled = false
            emojiButton.addSubview(imageView)
            imageView.snp.makeConstraints { make in
                make.leading.equalToSuperview().offset(Metric.chipHorizontalPadding)
                make.top.equalToSuperview().offset(emojiTop)
                make.width.height.equalTo(Metric.chipEmojiSize)
            }

            chip.snp.makeConstraints { make in
                make.width.equalTo(chipWidth)
                make.height.equalTo(chipHeight)
            }
            return (chip, chipWidth)
        }

        if let emojiImage = emojiImage {
            let chipWidth = Metric.chipEmojiSize + Metric.chipHorizontalPadding * 2
            let chipHeight = Metric.chipEmojiSize + Metric.chipVerticalPadding * 2
            let reaction = item.reaction
            let emojiButton = ReactionEmojiButton(
                pressedColor: pressedColor,
                cornerRadius: Metric.chipCornerRadius,
                maskedCorners: Self.emojiButtonCorners(hasLabel: false, isMultiLine: false, isRTL: isRTL),
                onTap: isInteractive ? { [weak self] in
                    self?.handleEmojiTap(reaction: reaction)
                } : nil
            )
            chip.addSubview(emojiButton)
            emojiButton.snp.makeConstraints { make in
                make.edges.equalToSuperview()
            }

            let imageView = UIImageView(image: emojiImage)
            imageView.contentMode = .scaleAspectFit
            imageView.isUserInteractionEnabled = false
            emojiButton.addSubview(imageView)
            imageView.snp.makeConstraints { make in
                make.center.equalToSuperview()
                make.width.height.equalTo(Metric.chipEmojiSize)
            }
            chip.snp.makeConstraints { make in
                make.width.equalTo(chipWidth)
                make.height.equalTo(chipHeight)
            }
            return (chip, chipWidth)
        }

        if hasLabel {
            let font = FontScheme.fontCaption
            let availableTextWidth = max(0, maxChipWidth - Metric.chipHorizontalPadding * 2)
            let attributedText = Self.makeChipAttributedText(
                label: labelText,
                font: font,
                textColor: colors.textColorSecondary,
                headerInsetWidth: nil,
                isRTL: isRTL
            )
            let measured = Self.measureAttributedText(
                attributedText,
                maxWidth: availableTextWidth,
                minFirstLineHeight: font.lineHeight
            )
            let chipWidth = min(maxChipWidth, measured.width + Metric.chipHorizontalPadding * 2)
            let chipHeight = measured.height + Metric.chipVerticalPadding * 2

            let label = UILabel()
            label.numberOfLines = 0
            label.attributedText = attributedText
            label.isUserInteractionEnabled = false
            chip.addSubview(label)
            label.snp.makeConstraints { make in
                make.leading.trailing.equalToSuperview().inset(Metric.chipHorizontalPadding)
                make.top.bottom.equalToSuperview().inset(Metric.chipVerticalPadding)
            }
            chip.snp.makeConstraints { make in
                make.width.equalTo(chipWidth)
                make.height.equalTo(chipHeight)
            }
            return (chip, chipWidth)
        }

        return (chip, 0)
    }

    private static func emojiButtonCorners(hasLabel: Bool, isMultiLine: Bool, isRTL: Bool) -> CACornerMask {
        if !hasLabel {
            return [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        }
        if isRTL {
            return isMultiLine
                ? [.layerMaxXMinYCorner]
                : [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        }
        return isMultiLine
            ? [.layerMinXMinYCorner]
            : [.layerMinXMinYCorner, .layerMinXMaxYCorner]
    }

    private static func makeChipAttributedText(
        label: String,
        font: UIFont,
        textColor: UIColor,
        headerInsetWidth: CGFloat?,
        isRTL: Bool
    ) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byWordWrapping
        paragraphStyle.alignment = isRTL ? .right : .left
        paragraphStyle.baseWritingDirection = isRTL ? .rightToLeft : .leftToRight

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paragraphStyle
        ]

        let result = NSMutableAttributedString()
        if let headerInsetWidth = headerInsetWidth {
            let attachment = NSTextAttachment()
            attachment.image = transparentPlaceholderImage
            let attachmentY = (font.ascender + font.descender - Metric.chipEmojiSize) / 2
            attachment.bounds = CGRect(x: 0, y: attachmentY, width: headerInsetWidth, height: Metric.chipEmojiSize)
            let attachmentString = NSMutableAttributedString(attachment: attachment)
            attachmentString.addAttributes(attributes, range: NSRange(location: 0, length: attachmentString.length))
            result.append(attachmentString)
            result.append(NSAttributedString(string: (isRTL ? rlm : lrm) + wordJoiner + label, attributes: attributes))
        } else {
            result.append(NSAttributedString(string: label, attributes: attributes))
        }
        return result
    }

    private static func measureAttributedText(
        _ attributedText: NSAttributedString,
        maxWidth: CGFloat,
        minFirstLineHeight: CGFloat
    ) -> MeasuredTextLayout {
        let storage = NSTextStorage(attributedString: attributedText)
        let layoutManager = NSLayoutManager()
        let textContainer = NSTextContainer(size: CGSize(width: max(maxWidth, 1), height: .greatestFiniteMagnitude))
        textContainer.lineFragmentPadding = 0
        textContainer.maximumNumberOfLines = 0
        textContainer.lineBreakMode = .byWordWrapping
        layoutManager.addTextContainer(textContainer)
        storage.addLayoutManager(layoutManager)

        layoutManager.ensureLayout(for: textContainer)
        let glyphRange = layoutManager.glyphRange(for: textContainer)

        var maxLineWidth: CGFloat = 0
        var firstLineHeight: CGFloat = minFirstLineHeight
        var lineCount = 0
        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { lineRect, usedRect, _, _, _ in
            if lineCount == 0 {
                firstLineHeight = max(lineRect.height, minFirstLineHeight)
            }
            lineCount += 1
            maxLineWidth = max(maxLineWidth, usedRect.width)
        }

        let usedRect = layoutManager.usedRect(for: textContainer)
        let compactWidth = min(maxWidth, ceil(maxLineWidth) + 1)
        let height = max(ceil(usedRect.height), minFirstLineHeight)
        return MeasuredTextLayout(
            width: compactWidth,
            height: height,
            firstLineHeight: firstLineHeight,
            isMultiLine: lineCount > 1
        )
    }

    private static func emojiImage(for reactionID: String) -> UIImage? {
        guard let image = ReactionEmojiRenderer.image(for: reactionID), image.size != .zero else {
            return nil
        }
        return image
    }

    static func reactionLabel(_ reaction: MessageReaction, users: [UserProfile] = []) -> String {
        let totalUserCount = reaction.totalUserCount
        guard totalUserCount > 0 else { return "" }

        let sourceUsers = users.isEmpty ? reaction.partialUserList : users
        var seenUserIDs: Set<String> = []
        var names: [String] = []
        names.reserveCapacity(sourceUsers.count)

        for user in sourceUsers {
            let userID = user.userID.trimmingCharacters(in: .whitespacesAndNewlines)
            if userID.isEmpty || seenUserIDs.insert(userID).inserted {
                let nickname = user.nickname?.trimmingCharacters(in: .whitespacesAndNewlines)
                let displayName = (nickname?.isEmpty == false ? nickname : nil) ?? (userID.isEmpty ? nil : userID)
                if let displayName = displayName {
                    names.append(displayName)
                }
            }
        }

        if names.isEmpty {
            return "\(totalUserCount)"
        }
        return names.joined(separator: nameSeparator)
    }
}
