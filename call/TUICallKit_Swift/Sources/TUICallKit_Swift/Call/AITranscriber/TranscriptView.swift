import AtomicXCore
import Combine
import SnapKit
import UIKit

final class TranscriptView: UIView {

    var onTap: (() -> Void)?
    var maxHeight: CGFloat = .greatestFiniteMagnitude {
        didSet {
            guard maxHeight != oldValue else { return }
            setNeedsLayout()
        }
    }

    private let scrollView = UIScrollView()
    private let listStack = UIStackView()
    private var scrollHeightConstraint: NSLayoutConstraint?
    private var scrollHeight: CGFloat = 0
    private let hintLabel = UILabel()
    private let hintContainer = UIView()
    private var cancellables = Set<AnyCancellable>()
    private var transcriberCancellable: AnyCancellable?
    private var subscribedCallId = ""
    private var latestMessages: [TranscriberMessage] = []
    private var groups: [CaptionGroup] = []
    private var rowViews: [String: CaptionRowView] = [:]
    private var retiredSegmentIds = Set<String>()
    private var silenceTimers: [String: DispatchWorkItem] = [:]
    private var hintWorkItem: DispatchWorkItem?
    private var isHintVisible = false
    private var needsInitialSnapshot = true
    private var followsLatest = true
    private var isProgrammaticScroll = false

    private static let maxGroups = 2
    private static let silenceDelay: TimeInterval = 3
    private static let hintDuration: TimeInterval = 3
    private static let motionDuration: TimeInterval = 0.3
    private static let hintVerticalPadding: CGFloat = 12
    private static let bottomTolerance: CGFloat = 2
    private static let contentInsets = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
    private static let cardColor = UIColor(red: 52 / 255, green: 56 / 255, blue: 66 / 255, alpha: 0.56)

    private var hasContent: Bool { isHintVisible || !groups.isEmpty }

    private var animationsEnabled: Bool {
        window != nil && !isHidden && !UIAccessibility.isReduceMotionEnabled
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
        subscribeState()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        silenceTimers.values.forEach { $0.cancel() }
        hintWorkItem?.cancel()
    }

    func showEnabledHint() {
        hintWorkItem?.cancel()
        rowViews.values.forEach { $0.removeFromSuperview() }
        rowViews.removeAll()
        listStack.arrangedSubviews.forEach {
            listStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        isHintVisible = true
        styleHint()
        if hintContainer.superview == nil {
            listStack.addArrangedSubview(hintContainer)
            prepareEntering(hintContainer)
        }
        commitLayout()
        let work = DispatchWorkItem { [weak self] in self?.endHint() }
        hintWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hintDuration, execute: work)
    }

    private func setupViews() {
        backgroundColor = Self.cardColor
        layer.cornerRadius = 12
        clipsToBounds = true
        alpha = 0
        isUserInteractionEnabled = false
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))

        scrollView.showsVerticalScrollIndicator = true
        scrollView.alwaysBounceVertical = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.clipsToBounds = true
        scrollView.delegate = self
        addSubview(scrollView)
        scrollView.snp.makeConstraints { make in
            make.top.equalToSuperview().inset(Self.contentInsets.top)
            make.bottom.equalToSuperview().inset(Self.contentInsets.bottom)
            make.leading.trailing.equalToSuperview().inset(Self.contentInsets.left)
        }
        let heightConstraint = scrollView.heightAnchor.constraint(equalToConstant: 0)
        heightConstraint.isActive = true
        scrollHeightConstraint = heightConstraint

        listStack.axis = .vertical
        listStack.spacing = 8
        listStack.alignment = .fill
        scrollView.addSubview(listStack)
        listStack.snp.makeConstraints { make in
            make.edges.equalToSuperview()
            make.width.equalToSuperview()
        }

        hintLabel.numberOfLines = 0
        hintContainer.addSubview(hintLabel)
        hintLabel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.bottom.equalToSuperview().inset(Self.hintVerticalPadding)
        }
        styleHint()
    }

    private func styleHint() {
        let size = CallKitConfig.shared.transcriptFontSize
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = size.textLineHeight
        style.maximumLineHeight = size.textLineHeight
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        hintLabel.attributedText = NSAttributedString(
            string: CallKitResources.text("callkit.cc.enabled_hint"),
            attributes: [
                .font: UIFont.systemFont(ofSize: size.textFontSize),
                .foregroundColor: UIColor.white.withAlphaComponent(0.86),
                .paragraphStyle: style,
            ]
        )
    }

    private func subscribeState() {
        CallStore.shared.state
            .subscribe(StatePublisherSelector { $0.activeCall.callId })
            .receive(on: RunLoop.main)
            .sink { [weak self] callId in self?.subscribeTranscriber(callId: callId) }
            .store(in: &cancellables)

        CallKitConfig.shared.transcriptionChanged
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.applyConfigChange() }
            .store(in: &cancellables)
    }

    private func subscribeTranscriber(callId: String) {
        guard callId != subscribedCallId else { return }
        subscribedCallId = callId
        transcriberCancellable = nil
        resetStream(retireCurrent: false)
        latestMessages = []
        retiredSegmentIds.removeAll()
        needsInitialSnapshot = true
        guard !callId.isEmpty else { return }
        let store = AITranscriberStore.create(roomID: callId)
        transcriberCancellable = store.state
            .subscribe(StatePublisherSelector { $0.realtimeMessageList })
            .receive(on: RunLoop.main)
            .sink { [weak self] list in self?.applyMessages(list) }
    }

    private func applyConfigChange() {
        guard CallKitConfig.shared.enableAITranscriber else {
            resetStream(retireCurrent: true)
            return
        }
        groups.forEach { rowViews[$0.speakerId]?.configure(with: $0.message) }
        if isHintVisible { styleHint() }
        commitLayout()
    }

    private func applyMessages(_ list: [TranscriberMessage]) {
        latestMessages = list
        if needsInitialSnapshot {
            needsInitialSnapshot = false
            list.filter(\.isCompleted).forEach { retiredSegmentIds.insert($0.segmentId) }
        }
        guard CallKitConfig.shared.enableAITranscriber else {
            list.forEach { retiredSegmentIds.insert($0.segmentId) }
            return
        }

        var latest: [String: TranscriberMessage] = [:]
        var order: [String] = []
        for message in list where !retiredSegmentIds.contains(message.segmentId) {
            let speaker = message.speakerUserId
            order.removeAll { $0 == speaker }
            order.append(speaker)
            latest[speaker] = message
        }

        for index in groups.indices {
            guard let message = latest[groups[index].speakerId] else { continue }
            if Self.hasUpdate(from: groups[index].message, to: message) {
                cancelSilence(for: groups[index].speakerId)
            }
            groups[index].message = message
        }
        let shown = Set(groups.map(\.speakerId))
        for speaker in order where !shown.contains(speaker) {
            guard let message = latest[speaker] else { continue }
            groups.append(CaptionGroup(speakerId: speaker, message: message))
        }
        while groups.count > Self.maxGroups {
            retireSpeaker(groups.removeFirst().speakerId)
        }
        groups.forEach { updateSilenceTimer(for: $0) }
        if isHintVisible, !groups.isEmpty {
            hintWorkItem?.cancel()
            endHint()
            return
        }
        render()
    }

    private func updateSilenceTimer(for group: CaptionGroup) {
        let speaker = group.speakerId
        guard silenceTimers[speaker] == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.expireGroup(speakerId: speaker) }
        silenceTimers[speaker] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.silenceDelay, execute: work)
    }

    private static func hasUpdate(from old: TranscriberMessage, to new: TranscriberMessage) -> Bool {
        old.segmentId != new.segmentId || old.sourceText != new.sourceText
            || old.translationTexts != new.translationTexts || old.isCompleted != new.isCompleted
    }

    private func cancelSilence(for speaker: String) {
        silenceTimers.removeValue(forKey: speaker)?.cancel()
    }

    private func expireGroup(speakerId: String) {
        silenceTimers[speakerId] = nil
        groups.removeAll { $0.speakerId == speakerId }
        retireSpeaker(speakerId)
        render()
    }

    private func retireSpeaker(_ speaker: String) {
        cancelSilence(for: speaker)
        latestMessages.filter { $0.speakerUserId == speaker }.forEach { retiredSegmentIds.insert($0.segmentId) }
    }

    private func resetStream(retireCurrent: Bool) {
        silenceTimers.values.forEach { $0.cancel() }
        silenceTimers.removeAll()
        hintWorkItem?.cancel()
        hintWorkItem = nil
        isHintVisible = false
        hintContainer.removeFromSuperview()
        groups.removeAll()
        rowViews.values.forEach { $0.removeFromSuperview() }
        rowViews.removeAll()
        if retireCurrent {
            latestMessages.forEach { retiredSegmentIds.insert($0.segmentId) }
        }
        alpha = 0
        isUserInteractionEnabled = false
        followsLatest = true
        scrollHeight = -1
        applyScrollHeight()
        scrollView.setContentOffset(.zero, animated: false)
        superview?.setNeedsLayout()
    }

    private func endHint() {
        hintWorkItem = nil
        isHintVisible = false
        hintContainer.removeFromSuperview()
        render()
    }

    private func render() {
        guard !isHintVisible else {
            commitLayout()
            return
        }
        let wanted = Set(groups.map(\.speakerId))
        for (speaker, row) in rowViews where !wanted.contains(speaker) {
            rowViews[speaker] = nil
            retire(row)
        }
        for group in groups {
            if let row = rowViews[group.speakerId] {
                row.configure(with: group.message)
            } else {
                let row = CaptionRowView()
                row.configure(with: group.message)
                rowViews[group.speakerId] = row
                listStack.addArrangedSubview(row)
                prepareEntering(row)
            }
        }
        commitLayout()
    }

    private func prepareEntering(_ view: UIView) {
        guard animationsEnabled else { return }
        UIView.performWithoutAnimation {
            view.alpha = 0
            view.transform = CGAffineTransform(translationX: 0, y: 10)
        }
        makeAnimator {
            view.alpha = 1
            view.transform = .identity
        }
    }

    private func retire(_ row: UIView) {
        guard animationsEnabled, row.superview != nil else {
            listStack.removeArrangedSubview(row)
            row.removeFromSuperview()
            return
        }
        makeAnimator {
            row.alpha = 0
        } completion: {
            self.listStack.removeArrangedSubview(row)
            row.removeFromSuperview()
            self.layoutIfNeeded()
            self.applyScrollHeight()
            self.superview?.layoutIfNeeded()
            self.scrollToLatestIfNeeded()
        }
    }

    private func scrollToLatestIfNeeded() {
        scrollView.layoutIfNeeded()
        let maxOffset = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        guard maxOffset > 0 else { return }
        guard followsLatest, abs(scrollView.contentOffset.y - maxOffset) > 0.5 else { return }
        isProgrammaticScroll = true
        scrollView.setContentOffset(CGPoint(x: 0, y: maxOffset), animated: false)
        isProgrammaticScroll = false
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyScrollHeight()
        scrollToLatestIfNeeded()
    }

    private func applyScrollHeight() {
        let width = max(0, scrollView.bounds.width)
        let contentHeight: CGFloat
        if hasContent, width > 0 {
            contentHeight = listStack.systemLayoutSizeFitting(
                CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel
            ).height
        } else {
            contentHeight = 0
        }
        let limit = maxHeight.isFinite
            ? max(0, maxHeight - Self.contentInsets.top - Self.contentInsets.bottom)
            : CGFloat.greatestFiniteMagnitude
        let target = min(contentHeight, limit)
        guard abs(target - scrollHeight) > 0.5 else { return }
        scrollHeight = target
        scrollHeightConstraint?.constant = target
        scrollView.layoutIfNeeded()
    }

    private func commitLayout() {
        let visible = hasContent
        isUserInteractionEnabled = visible
        layoutIfNeeded()
        let apply = {
            self.alpha = visible ? 1 : 0
            self.listStack.arrangedSubviews.forEach { $0.alpha = 1 }
            self.applyScrollHeight()
            self.superview?.layoutIfNeeded()
        }
        guard animationsEnabled else {
            apply()
            return
        }
        makeAnimator(apply)
    }

    private func makeAnimator(_ animations: @escaping () -> Void, completion: (() -> Void)? = nil) {
        let timing = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.22, y: 0.61), controlPoint2: CGPoint(x: 0.36, y: 1))
        let animator = UIViewPropertyAnimator(duration: Self.motionDuration, timingParameters: timing)
        animator.addAnimations(animations)
        if let completion {
            animator.addCompletion { _ in completion() }
        }
        animator.startAnimation()
    }

    @objc private func handleTap() {
        guard hasContent else { return }
        onTap?()
    }
}

extension TranscriptView: UIScrollViewDelegate {

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isProgrammaticScroll else { return }
        let maxOffset = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        followsLatest = scrollView.contentOffset.y >= maxOffset - Self.bottomTolerance
    }
}

private struct CaptionGroup {
    let speakerId: String
    var message: TranscriberMessage
}

private final class CaptionRowView: UIView {

    private let nameLabel = UILabel()
    private let textLabel = UILabel()
    private let sourceLabel = UILabel()
    private let sourceContainer = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        nameLabel.numberOfLines = 0
        textLabel.numberOfLines = 0
        sourceLabel.numberOfLines = 0

        let sourceBar = UIView()
        sourceBar.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        sourceContainer.addSubview(sourceBar)
        sourceContainer.addSubview(sourceLabel)
        sourceBar.snp.makeConstraints { make in
            make.leading.top.bottom.equalToSuperview()
            make.width.equalTo(2.5)
        }
        sourceLabel.snp.makeConstraints { make in
            make.leading.equalTo(sourceBar.snp.trailing).offset(8)
            make.top.bottom.trailing.equalToSuperview()
        }

        let stack = UIStackView(arrangedSubviews: [nameLabel, textLabel, sourceContainer])
        stack.axis = .vertical
        stack.spacing = 4
        addSubview(stack)
        stack.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with message: TranscriberMessage) {
        let config = CallKitConfig.shared
        let size = config.transcriptFontSize
        let name = message.speakerUserName.isEmpty ? message.speakerUserId : message.speakerUserName
        let display = Self.displayText(for: message)
        let auxColor = UIColor.white.withAlphaComponent(0.62)
        nameLabel.attributedText = Self.lineText(name, font: .systemFont(ofSize: size.auxFontSize),
                                                 color: auxColor, lineHeight: size.auxLineHeight)
        textLabel.attributedText = Self.lineText(display, font: .systemFont(ofSize: size.textFontSize),
                                                 color: .white, lineHeight: size.textLineHeight)
        let showSource = config.showOriginalTranscript && !message.sourceText.isEmpty && display != message.sourceText
        sourceContainer.isHidden = !showSource
        if showSource {
            sourceLabel.attributedText = Self.lineText(message.sourceText, font: .systemFont(ofSize: size.auxFontSize),
                                                       color: auxColor, lineHeight: size.auxLineHeight)
        }
    }

    private static func lineText(_ text: String, font: UIFont, color: UIColor,
                                 lineHeight: CGFloat) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ])
    }

    private static func displayText(for message: TranscriberMessage) -> String {
        if let target = targetLanguage, let text = message.translationTexts[target], !text.isEmpty {
            return text
        }
        return message.sourceText
    }

    private static var targetLanguage: TranslationLanguage? {
        switch CallKitConfig.shared.transcriptionTargetLanguage {
        case "zh": return .chinese
        case "en": return .english
        case "ko": return .korean
        case "ja": return .japanese
        default: return nil
        }
    }
}
