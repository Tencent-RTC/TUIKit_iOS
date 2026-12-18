import Foundation
import UIKit
import SnapKit
import Combine

final class MessageAuxiliaryTextBubbleView: UIView {
    var onLongPress: (() -> Void)?

    var bubbleMaxWidthRatio: CGFloat = ChatMessageListConfig.defaultBubbleMaxWidthRatio {
        didSet {
            maxWidthConstraint?.constant = maxBubbleWidth
            updatePreferredMaxLayoutWidths()
            invalidateIntrinsicContentSize()
        }
    }

    override var intrinsicContentSize: CGSize {
        let maxContentWidth = max(0, maxBubbleWidth - 2 * Self.horizontalInset)
        if !contentLabel.isHidden {
            let contentSize = contentLabel.sizeThatFits(CGSize(width: maxContentWidth, height: .greatestFiniteMagnitude))
            var contentWidth = contentSize.width
            var totalHeight = Self.verticalInset + contentSize.height + Self.verticalInset
            if !footerLabel.isHidden, let footerText = footerLabel.text, !footerText.isEmpty {
                let footerSize = footerLabel.sizeThatFits(CGSize(width: maxContentWidth, height: .greatestFiniteMagnitude))
                contentWidth = max(contentWidth, footerSize.width)
                totalHeight += Self.footerTopSpacing + footerSize.height
            }
            return CGSize(
                width: min(ceil(contentWidth) + 2 * Self.horizontalInset, maxBubbleWidth),
                height: ceil(totalHeight)
            )
        }
        let indicatorSize = loadingIndicator.intrinsicContentSize
        return CGSize(
            width: indicatorSize.width * Self.loadingIndicatorScale + 2 * Self.horizontalInset,
            height: indicatorSize.height * Self.loadingIndicatorScale + 2 * Self.verticalInset
        )
    }

    private static let cornerRadius = MetricsScheme.chatBubbleRadius

    private static let verticalInset = MetricsScheme.chatBubblePaddingV

    private static let horizontalInset = MetricsScheme.chatBubblePaddingH

    private static let footerTopSpacing = CGFloat(SpacingScheme.iconTextSpacing)

    private static let contentLineHeightMultiple: CGFloat = 1.3

    private static let contentLineHeight: CGFloat = 24

    private static let inlineEmojiSize: CGFloat = MetricsScheme.inlineEmojiSize

    private var maxBubbleWidth: CGFloat {
        return UIScreen.main.bounds.width * bubbleMaxWidthRatio
    }

    private var maxWidthConstraint: NSLayoutConstraint?

    private static let loadingIndicatorScale: CGFloat = 0.8


    private let contentLabel = UILabel()

    private let footerLabel = UILabel()

    private let loadingIndicator = UIActivityIndicatorView(style: .medium)

    private var lastContentText: String?

    private var themeCancellable: AnyCancellable?

    init() {
        super.init(frame: .zero)
        constructViewHierarchy()
        activateConstraints()
        setupViewStyle()
        bindInteraction()
        observeThemeChanges()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(isSelf: Bool, isLoading: Bool, contentText: String?, footerText: String?) {
        applyColors()

        if isLoading {
            loadingIndicator.startAnimating()
            contentLabel.isHidden = true
            footerLabel.isHidden = true
            loadingIndicator.snp.remakeConstraints { make in
                make.center.equalToSuperview()
                make.top.equalToSuperview().offset(Self.verticalInset)
                make.bottom.equalToSuperview().offset(-Self.verticalInset)
            }
            contentLabel.snp.remakeConstraints { make in
                make.top.equalToSuperview().offset(Self.verticalInset)
                make.leading.equalToSuperview().offset(Self.horizontalInset)
                make.trailing.equalToSuperview().offset(-Self.horizontalInset)
            }
            footerLabel.snp.remakeConstraints { make in
                make.top.equalTo(contentLabel.snp.bottom).offset(Self.footerTopSpacing)
                make.leading.equalTo(contentLabel)
                make.trailing.lessThanOrEqualTo(contentLabel)
                make.bottom.equalToSuperview().offset(-Self.verticalInset)
            }
        } else {
            contentLabel.isHidden = false
            applyContentText(contentText)
            if let footer = footerText, !footer.isEmpty {
                footerLabel.isHidden = false
                footerLabel.text = footer
            } else {
                footerLabel.isHidden = true
                footerLabel.text = nil
            }
            contentLabel.snp.remakeConstraints { make in
                make.top.equalToSuperview().offset(Self.verticalInset)
                make.leading.equalToSuperview().offset(Self.horizontalInset)
                make.trailing.equalToSuperview().offset(-Self.horizontalInset)
                if footerLabel.isHidden {
                    make.bottom.equalToSuperview().offset(-Self.verticalInset)
                }
            }
            if !footerLabel.isHidden {
                footerLabel.snp.remakeConstraints { make in
                    make.top.equalTo(contentLabel.snp.bottom).offset(Self.footerTopSpacing)
                    make.leading.equalTo(contentLabel)
                    make.trailing.lessThanOrEqualTo(contentLabel)
                    make.bottom.equalToSuperview().offset(-Self.verticalInset)
                }
            } else {
                footerLabel.snp.removeConstraints()
            }
            loadingIndicator.stopAnimating()
        }
        updatePreferredMaxLayoutWidths()
        invalidateIntrinsicContentSize()
    }

    func reset() {
        loadingIndicator.stopAnimating()
        contentLabel.attributedText = nil
        contentLabel.isHidden = false
        lastContentText = nil
        footerLabel.text = nil
        footerLabel.isHidden = true
        onLongPress = nil
        invalidateIntrinsicContentSize()
    }

    private func constructViewHierarchy() {
        addSubview(loadingIndicator)
        addSubview(contentLabel)
        addSubview(footerLabel)
    }

    private func activateConstraints() {
        let constraint = widthAnchor.constraint(lessThanOrEqualToConstant: maxBubbleWidth)
        constraint.isActive = true
        maxWidthConstraint = constraint
        loadingIndicator.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.top.greaterThanOrEqualToSuperview().offset(Self.verticalInset)
            make.bottom.lessThanOrEqualToSuperview().offset(-Self.verticalInset)
        }
        contentLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Self.verticalInset)
            make.leading.equalToSuperview().offset(Self.horizontalInset)
            make.trailing.equalToSuperview().offset(-Self.horizontalInset)
        }
        footerLabel.snp.makeConstraints { make in
            make.top.equalTo(contentLabel.snp.bottom).offset(Self.footerTopSpacing)
            make.leading.equalTo(contentLabel)
            make.trailing.lessThanOrEqualTo(contentLabel)
            make.bottom.equalToSuperview().offset(-Self.verticalInset)
        }
    }

    private func setupViewStyle() {
        layer.cornerRadius = Self.cornerRadius
        clipsToBounds = true
        contentLabel.numberOfLines = 0
        footerLabel.font = FontScheme.fontCaption
        loadingIndicator.hidesWhenStopped = true
        loadingIndicator.transform = CGAffineTransform(scaleX: Self.loadingIndicatorScale, y: Self.loadingIndicatorScale)
        updatePreferredMaxLayoutWidths()
    }

    private func updatePreferredMaxLayoutWidths() {
        let maxContentWidth = max(0, maxBubbleWidth - 2 * Self.horizontalInset)
        contentLabel.preferredMaxLayoutWidth = maxContentWidth
        footerLabel.preferredMaxLayoutWidth = maxContentWidth
    }

    private func bindInteraction() {
        isUserInteractionEnabled = true
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:))))
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        onLongPress?()
    }

    private func applyColors() {
        let colors = TUIChatKitTheme.colors
        backgroundColor = colors.bgColorBubbleReciprocal
        footerLabel.textColor = colors.textColorTertiary
        applyContentText(lastContentText)
    }

    private func applyContentText(_ text: String?) {
        lastContentText = text
        guard let text = text, !text.isEmpty else {
            contentLabel.attributedText = nil
            return
        }
        let contentColor = TUIChatKitTheme.colors.textColorPrimary
        contentLabel.textAlignment = .natural
        if text.contains("[TUIEmoji_") {
            let source = EmojiManager.shared.createAttributedStringFromEmojiCodes(from: text)
            let mutable = NSMutableAttributedString(attributedString: source)
            EmojiManager.shared.applyInlineEmojiLayout(
                to: mutable,
                font: FontScheme.fontBody,
                textColor: contentColor,
                emojiSize: Self.inlineEmojiSize,
                lineHeight: max(Self.contentLineHeight, FontScheme.fontBody.lineHeight)
            )
            contentLabel.attributedText = mutable
        } else {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .natural
            paragraph.lineHeightMultiple = Self.contentLineHeightMultiple
            contentLabel.attributedText = NSAttributedString(string: text, attributes: [
                .font: FontScheme.fontBody,
                .foregroundColor: contentColor,
                .paragraphStyle: paragraph
            ])
        }
    }

    private func observeThemeChanges() {
        themeCancellable = ThemeState.shared.$currentTheme
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.applyColors()
            }
    }
}
