import UIKit

final class AICallTranscriptView: UITableView {
    internal var plainTranscript = false
    private static let bottomInset: CGFloat = 8

    private static let progressKeyPrefix = "aicall_"

    private var entries: [AICallTranscriptEntry] = []
    private var pacedMessageKeys: Set<String> = []
    private var contentSizeObservation: NSKeyValueObservation?
    private var isPinnedToBottom = true
    private var isUserDragging = false
    private static let speechRefreshInterval: TimeInterval = 0.05
    private var speechTimer: Timer?

    deinit {
        speechTimer?.invalidate()
        for key in pacedMessageKeys {
            StreamingMarkdownView.discardProgress(msgID: key)
        }
    }

    override init(frame: CGRect, style: UITableView.Style) {
        super.init(frame: frame, style: .plain)
        backgroundColor = .clear
        separatorStyle = .none
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        alwaysBounceHorizontal = false
        isDirectionalLockEnabled = true
        contentInset = UIEdgeInsets(top: Self.bottomInset, left: 0, bottom: Self.bottomInset, right: 0)
        register(AICallTranscriptCell.self, forCellReuseIdentifier: AICallTranscriptCell.reuseID)
        dataSource = self
        delegate = self
        contentSizeObservation = observe(\.contentSize, options: [.new]) { [weak self] _, _ in
            self?.pinToBottom()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        pinToBottom()
    }

    func submit(_ newEntries: [AICallTranscriptEntry]) {
        isPinnedToBottom = true
        entries = newEntries
        for entry in newEntries where !entry.isUser {
            if let key = Self.progressKey(of: entry) {
                pacedMessageKeys.insert(key)
            }
        }
        reloadData()
        layoutIfNeeded()
        updateSpeechTimer()
        pinToBottom(force: true)
        DispatchQueue.main.async { [weak self] in
            self?.pinToBottom(force: true)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateSpeechTimer()
    }

    private func updateSpeechTimer() {
        let needsTimer = plainTranscript && window != nil && entries.contains { $0.speechProgress?.isSettled == false }
        if !needsTimer { speechTimer?.invalidate(); speechTimer = nil; return }
        guard speechTimer == nil else { return }
        speechTimer = Timer.scheduledTimer(withTimeInterval: Self.speechRefreshInterval, repeats: true) { [weak self] _ in
            self?.refreshSpeechText()
        }
    }

    private func refreshSpeechText() {
        for indexPath in indexPathsForVisibleRows ?? [] {
            guard entries.indices.contains(indexPath.row),
                  let cell = cellForRow(at: indexPath) as? AICallTranscriptCell else { continue }
            cell.configure(entries[indexPath.row], availableWidth: bounds.width, plainTranscript: true, onHeightChange: {})
        }
        refreshRowHeights()
        pinToBottom(force: true)
        updateSpeechTimer()
    }

    private func pinToBottom(force: Bool = false) {
        guard !entries.isEmpty, bounds.height > 0 else { return }
        guard force || (isPinnedToBottom && !isUserDragging && !isDecelerating) else { return }
        let maxOffsetY = contentSize.height - bounds.height + adjustedContentInset.bottom
        guard maxOffsetY > -adjustedContentInset.top else { return }
        if contentOffset.y != maxOffsetY {
            setContentOffset(CGPoint(x: 0, y: maxOffsetY), animated: false)
        }
    }

    fileprivate static func progressKey(of entry: AICallTranscriptEntry) -> String? {
        guard let msgID = entry.msgID, !msgID.isEmpty else { return nil }
        return progressKeyPrefix + msgID
    }

    fileprivate func refreshRowHeights() {
        UIView.performWithoutAnimation {
            beginUpdates()
            endUpdates()
        }
    }

    private func updatePinState() {
        if isUserDragging || isDecelerating { isPinnedToBottom = false }
    }
}

extension AICallTranscriptView: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        entries.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: AICallTranscriptCell.reuseID, for: indexPath) as! AICallTranscriptCell
        cell.configure(entries[indexPath.row], availableWidth: tableView.bounds.width, plainTranscript: plainTranscript) { [weak self] in
            self?.refreshRowHeights()
        }
        return cell
    }
}

extension AICallTranscriptView: UITableViewDelegate {
    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard indexPath.row == entries.count - 1 else { return }
        DispatchQueue.main.async { [weak self] in
            self?.pinToBottom()
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isUserDragging = true
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        isUserDragging = false
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updatePinState()
    }
}

private final class AICallTranscriptCell: UITableViewCell {
    static let reuseID = "AICallTranscriptCell"

    private static let userTextColor = UIColor(red: 0x8A / 255.0, green: 0x90 / 255.0, blue: 0x99 / 255.0, alpha: 1)
    private static let assistantTextColor = UIColor(red: 0xF2 / 255.0, green: 0xF4 / 255.0, blue: 0xF6 / 255.0, alpha: 1)
    private static let failedTextColor = UIColor(red: 1.0, green: 0x5A / 255.0, blue: 0x5F / 255.0, alpha: 1)
    private static let verticalPadding: CGFloat = 6
    private static let horizontalPadding: CGFloat = 24
    private static let fontSize: CGFloat = 16
    private static let lineSpacing: CGFloat = 4
    private static let layoutKey = "aicall_transcript"

    private let contentLabel = UILabel()
    private let markdownView = StreamingMarkdownView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        contentLabel.font = .systemFont(ofSize: Self.fontSize)
        contentLabel.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [contentLabel, markdownView])
        stack.axis = .vertical
        contentView.addSubview(stack)
        pin(stack)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        markdownView.recycle()
        markdownView.onDisplayedHeightChange = nil
    }

    func configure(_ entry: AICallTranscriptEntry, availableWidth: CGFloat, plainTranscript: Bool,
                   onHeightChange: @escaping () -> Void) {
        let showsMarkdown = !plainTranscript && !entry.isUser && !entry.isFailed
        contentLabel.isHidden = showsMarkdown
        markdownView.isHidden = !showsMarkdown
        guard showsMarkdown else {
            markdownView.recycle()
            let fullText = plainTranscript && !entry.isUser ? AICallSpokenText.from(entry.text) : entry.text
            let text = plainTranscript && !entry.isUser && !entry.isFailed
                ? Self.revealedText(fullText, progress: entry.speechProgress) : fullText
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = Self.lineSpacing
            paragraph.alignment = .natural
            contentLabel.attributedText = NSAttributedString(string: text, attributes: [.paragraphStyle: paragraph])
            contentLabel.textColor = entry.isFailed ? Self.failedTextColor
                : (entry.isUser ? Self.userTextColor : Self.assistantTextColor)
            return
        }
        contentLabel.text = nil
        markdownView.onDisplayedHeightChange = onHeightChange
        let containerWidth = availableWidth > 0 ? availableWidth : UIScreen.main.bounds.width
        markdownView.bind(
            msgID: AICallTranscriptView.progressKey(of: entry) ?? "",
            markdown: entry.text,
            isStreaming: entry.isStreaming,
            textColor: Self.assistantTextColor,
            maxTextWidth: max(0, containerWidth - Self.horizontalPadding * 2),
            layoutKey: Self.layoutKey,
            revealLimiter: entry.speechProgress
        )
    }

    private static func revealedText(_ text: String, progress: AICallSpeechProgress?) -> String {
        guard let progress else { return text }
        var length = progress.revealLimit(forTotalLength: text.utf16.count)
        while length > 0 {
            if let range = Range(NSRange(location: 0, length: length), in: text) { return String(text[range]) }
            length -= 1
        }
        return ""
    }

    private func pin(_ view: UIView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Self.verticalPadding),
            view.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Self.verticalPadding),
            view.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Self.horizontalPadding),
            view.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -Self.horizontalPadding),
        ])
    }
}
