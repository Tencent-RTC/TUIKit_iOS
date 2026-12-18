import Foundation
import UIKit
import SnapKit

final class MessageInputQuotePreviewBar: UIView {
    private static let separatorHeight: CGFloat = 0

    // Quote card lines up with the input field: bar inset + voice button + gap (02-03 #269:79).
    private static let cardLeadingInset = CGFloat(SpacingScheme.smallSpacing) * 2 + MetricsScheme.inputIconSize

    private static let cardOuterInset = CGFloat(SpacingScheme.smallSpacing)

    private static let cardPadding = CGFloat(SpacingScheme.smallSpacing)

    private static let cardVerticalPadding: CGFloat = 6

    private static let cardMinHeight: CGFloat = 32

    private static let contentTrailingGap = CGFloat(SpacingScheme.smallSpacing)

    private static let closeButtonSize: CGFloat = 16

    private let cardView = UIView()

    var onClose: (() -> Void)?

    private let contentLabel = UILabel()

    private let closeButton: ExpandedHitButton = {
        let button = ExpandedHitButton(type: .system)
        button.hitAreaExpansion = 8
        return button
    }()

    private let separatorLine = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        constructViewHierarchy()
        activateConstraints()
        setupViewStyle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func alignCardHorizontally(to anchorView: UIView) {
        cardView.snp.remakeConstraints { make in
            make.leading.equalTo(anchorView.snp.leading)
            make.trailing.equalTo(anchorView.snp.trailing)
            make.top.equalToSuperview()
            make.bottom.equalToSuperview().offset(-Self.cardOuterInset).priority(.high)
        }
    }

    func configure(senderName: String, summary: String) {
        let rawText: String
        if senderName.isEmpty {
            rawText = summary
        } else if summary.isEmpty {
            rawText = senderName
        } else {
            rawText = "\(senderName)：\(summary)"
        }
        let colors = TUIChatKitTheme.colors
        contentLabel.attributedText = EmojiManager.shared.createStyledAttributedString(
            fromEmojiCodes: rawText,
            font: FontScheme.fontTip,
            textColor: colors.textColorSecondary
        )
    }

    func preferredHeight(forCardWidth cardWidth: CGFloat) -> CGFloat {
        let horizontalOverhead = Self.cardPadding * 2 + Self.contentTrailingGap + Self.closeButtonSize
        let labelWidth = max(cardWidth - horizontalOverhead, 1)
        let textHeight = contentLabel.sizeThatFits(
            CGSize(width: labelWidth, height: .greatestFiniteMagnitude)
        ).height
        let cardHeight = max(Self.cardMinHeight, ceil(textHeight) + Self.cardVerticalPadding * 2)
        return cardHeight + Self.cardOuterInset
    }

    private func constructViewHierarchy() {
        addSubview(separatorLine)
        addSubview(cardView)
        cardView.addSubview(contentLabel)
        cardView.addSubview(closeButton)
    }

    private func activateConstraints() {
        separatorLine.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(Self.separatorHeight)
        }

        cardView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.cardLeadingInset)
            make.trailing.equalToSuperview().offset(-Self.cardOuterInset)
            make.top.equalToSuperview()
            make.bottom.equalToSuperview().offset(-Self.cardOuterInset).priority(.high)
        }

        closeButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.cardPadding)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.closeButtonSize)
        }

        contentLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.cardPadding)
            make.trailing.equalTo(closeButton.snp.leading).offset(-Self.contentTrailingGap)
            make.top.greaterThanOrEqualToSuperview().offset(Self.cardVerticalPadding).priority(.high)
            make.bottom.lessThanOrEqualToSuperview().offset(-Self.cardVerticalPadding).priority(.high)
            make.centerY.equalToSuperview()
        }
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        backgroundColor = colors.bgColorBottomBar
        cardView.backgroundColor = colors.bgColorTagMask
        cardView.layer.cornerRadius = MetricsScheme.chatBubbleRadius
        clipsToBounds = true
        isHidden = true

        contentLabel.numberOfLines = 2
        contentLabel.lineBreakMode = .byTruncatingTail
        contentLabel.textAlignment = .natural

        separatorLine.backgroundColor = colors.strokeColorPrimary

        // 16pt textColorTertiary circle with a white cross (02-03 #269:79); the SVG only carries the cross glyph.
        closeButton.setImage(AtomicXChatResources.image(named: "input_quote_close")?.withRenderingMode(.alwaysTemplate), for: .normal)
        closeButton.tintColor = colors.textColorButton
        closeButton.backgroundColor = colors.textColorTertiary
        closeButton.layer.cornerRadius = Self.closeButtonSize / 2
        closeButton.clipsToBounds = true
        closeButton.addTarget(self, action: #selector(handleCloseTapped), for: .touchUpInside)
    }

    @objc private func handleCloseTapped() {
        onClose?()
    }
}
