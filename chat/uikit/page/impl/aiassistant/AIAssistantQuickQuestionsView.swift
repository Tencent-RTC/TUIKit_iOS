import SnapKit
import UIKit

/// 输入框正上方固定的一行快捷回复：纯文字、`·` 分隔、最多三条，超长整体省略。
///
/// 它占位参与布局（消息列表在它上方，不会被遮挡），带输入栏底色和一条顶部分隔线。
/// 问题用 attributedString 的 link 承载点击，样式保持正文色，不加下划线。
internal final class AIAssistantQuickQuestionsView: UIView {
    internal static let contentHeight: CGFloat = 34
    internal static let maxQuestions = 3

    private static let linkScheme = "ai-question"
    private static let horizontalInset: CGFloat = 16
    private static let verticalInset: CGFloat = 8
    private static let dividerHeight: CGFloat = 0.5

    private let divider = UIView()
    private let scrollView = UIScrollView()
    private let textView = UITextView()
    private var questions: [String] = []
    private var textWidthConstraint: NSLayoutConstraint?
    private let onSend: (String) -> Void

    internal override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Self.contentHeight)
    }

    internal init(onSend: @escaping (String) -> Void) {
        self.onSend = onSend
        super.init(frame: .zero)
        addSubview(divider)
        divider.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(Self.dividerHeight)
        }
        // The row can be wider than the screen: wrap the attributed text in a horizontal
        // UIScrollView so all quick questions stay reachable instead of being truncated.
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.backgroundColor = .clear
        addSubview(scrollView)
        scrollView.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Self.verticalInset)
            make.leading.equalToSuperview().offset(Self.horizontalInset)
            make.trailing.equalToSuperview().offset(-Self.horizontalInset)
            make.bottom.equalToSuperview()
        }

        textView.isEditable = false
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.textContainer.maximumNumberOfLines = 1
        textView.textContainer.lineBreakMode = .byClipping
        textView.delegate = self
        scrollView.addSubview(textView)
        textView.snp.makeConstraints { make in
            make.edges.equalTo(scrollView.contentLayoutGuide)
            make.height.equalTo(scrollView.frameLayoutGuide)
        }
        textWidthConstraint = textView.widthAnchor.constraint(equalToConstant: 0)
        textWidthConstraint?.isActive = true
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    internal override func layoutSubviews() {
        super.layoutSubviews()
        refreshTextWidth()
    }

    /// UITextView does not grow its intrinsic width with a single line of text, so the
    /// enclosing UIScrollView needs an explicit width constraint to become scrollable.
    private func refreshTextWidth() {
        let needed = (textView.attributedText?.size().width ?? 0) + 1
        textWidthConstraint?.constant = max(needed, scrollView.bounds.width)
    }

    /// 换成新的问题列表；传空数组即整行不显示内容（宿主负责把它从页面上摘掉）。
    internal func update(questions: [String]) {
        self.questions = Array(questions.prefix(Self.maxQuestions))
        applyColors()
        let colors = TUIChatKitTheme.colors
        let fontSize = FontScheme.fontSummary.pointSize
        let text = NSMutableAttributedString()
        for (index, question) in self.questions.enumerated() {
            if index > 0 {
                text.append(NSAttributedString(string: " · ", attributes: [
                    .font: UIFont.systemFont(ofSize: fontSize),
                    .foregroundColor: colors.textColorTertiary
                ]))
            }
            text.append(NSAttributedString(string: question, attributes: [
                .font: UIFont.systemFont(ofSize: fontSize),
                .foregroundColor: colors.textColorSecondary,
                .link: "\(Self.linkScheme)://\(index)"
            ]))
        }
        textView.attributedText = text
        // 链接沿用字符串自身的颜色，不加系统蓝和下划线
        textView.linkTextAttributes = [:]
        refreshTextWidth()
    }

    private func applyColors() {
        let colors = TUIChatKitTheme.colors
        backgroundColor = colors.bgColorBottomBar
        divider.backgroundColor = colors.strokeColorPrimary
    }
}

extension AIAssistantQuickQuestionsView: UITextViewDelegate {
    internal func textView(
        _ textView: UITextView,
        shouldInteractWith URL: URL,
        in characterRange: NSRange,
        interaction: UITextItemInteraction
    ) -> Bool {
        guard URL.scheme == Self.linkScheme,
              let index = Int(URL.host ?? ""),
              questions.indices.contains(index) else { return false }
        onSend(questions[index])
        return false
    }
}
