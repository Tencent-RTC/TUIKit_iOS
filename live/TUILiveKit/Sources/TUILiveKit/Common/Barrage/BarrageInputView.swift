import SnapKit
import UIKit

final class BarrageInputView: UIControl {
    private enum InputMode {
        case keyboard
        case emoji
    }

    var onSend: ((String) -> Void)?
    var onPresentationChanged: ((Bool) -> Void)?
    var inputBarLayoutView: UIView { inputBar }
    private var inputMode = InputMode.keyboard
    private weak var banCheckStore: BarrageUIStore?

    private enum Constants {
        static let horizontalInset: CGFloat = 12
        static let inputHeight: CGFloat = 52
        static let keyboardGap: CGFloat = 0
        static let textLeading: CGFloat = 12
        static let emojiButtonSize = CGSize(width: 24, height: 24)
        static let characterLimit: Int = 200
    }

    private let inputBar = UIView()
    private let inputContentView = UIView()
    private let textInput = LiveTextInputView(limit: Constants.characterLimit, maximumLines: 4, minimumHeight: 20)
    private let emojiButton = UIButton(type: .custom)
    private let emojiPanel = BarrageEmojiPanelView()
    private let keyboardPlaceholderView = UIView()
    private var emojiPanelHeight: CGFloat = 274

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureUI()
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardChanged), name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil)
        isHidden = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        NotificationCenter.default.removeObserver(self)
        stopAnimations()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopAnimations() }
    }

    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(dismiss))]
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        emojiPanel.snp.updateConstraints { make in make.height.equalTo(emojiPanelHeight + safeAreaInsets.bottom) }
    }

    func bind(to store: BarrageUIStore, checkBanOnOpen: Bool) {
        banCheckStore = checkBanOnOpen ? store : nil
        onSend = { [weak store] in store?.sendComment($0) }
    }

    @discardableResult func show(emoji: Bool = false) -> Bool {
        if banCheckStore?.isSelfMessageBanned() == true {
            LiveToast.show(BarrageUIStore.sendErrorMessage(code: 10017))
            return false
        }
        present(mode: emoji ? .emoji : .keyboard)
        return true
    }

    private func present(mode: InputMode) {
        let wasHidden = isHidden
        if wasHidden {
            emojiPanel.resetScrollPosition()
            keyboardPlaceholderView.alpha = 0
            if mode == .keyboard {
                emojiPanel.snp.updateConstraints { make in make.height.equalTo(safeAreaInsets.bottom) }
                inputBar.snp.updateConstraints { make in
                    make.bottom.equalTo(safeAreaLayoutGuide.snp.bottom).offset(-Constants.keyboardGap)
                }
            }
            isHidden = false
            onPresentationChanged?(true)
        }
        setInputMode(mode, forceRender: wasHidden)
    }

    func reset() {
        textInput.setContent("")
        updateTextState()
        dismiss()
    }

    private func configureUI() {
        backgroundColor = .clear
        addTarget(self, action: #selector(dismiss), for: .touchUpInside)

        inputBar.backgroundColor = CommentComposerStyle.containerBackground
        keyboardPlaceholderView.backgroundColor = CommentComposerStyle.containerBackground
        keyboardPlaceholderView.alpha = 0
        inputContentView.backgroundColor = CommentComposerStyle.inputBackground
        inputContentView.layer.cornerRadius = 16
        addSubview(emojiPanel)
        addSubview(keyboardPlaceholderView)
        addSubview(inputBar)
        inputBar.addSubview(inputContentView)

        let placeholder = LiveKitResources.localizedString("tuilivekit.comment.friendly_placeholder")
        textInput.textColor = CommentComposerStyle.textForeground
        textInput.tintColor = CommentComposerStyle.cursor
        textInput.font = CommentComposerStyle.inputFont
        textInput.placeholder = placeholder
        textInput.placeholderColor = CommentComposerStyle.placeholderForeground
        textInput.returnKeyType = .send
        textInput.enablesReturnKeyAutomatically = true
        textInput.characterLength = BarrageEmojiConverter.visibleLength
        textInput.characterPrefix = BarrageEmojiConverter.visiblePrefix
        textInput.onSubmit = { [weak self] in
            guard let self else { return }
            self.send()
        }
        textInput.onTextChanged = { [weak self] in
            guard let self else { return }
            self.updateTextState()
        }
        textInput.onBeginEditing = { [weak self] in
            guard let self, self.inputMode == .emoji else { return }
            self.setInputMode(.keyboard)
        }
        textInput.onLimitExceeded = { [weak self] in
            guard let self, self.window != nil else { return }
            LiveToast.show(
                LiveKitResources.localizedFormat("tuilivekit.comment.character_limit", Constants.characterLimit))
        }

        emojiButton.setImage(LiveKitResources.image(named: "live_emoji_icon"), for: .normal)
        emojiButton.setImage(LiveKitResources.image(named: "live_barrage_softkeyboard"), for: .selected)
        emojiButton.addTarget(self, action: #selector(toggleInputMode), for: .touchUpInside)
        emojiPanel.onSelect = { [weak self] emoji in
            guard let self else { return }
            self.insertEmoji(emoji)
        }
        emojiPanel.onDelete = { [weak self] in
            guard let self else { return }
            self.deleteFromInput()
        }
        emojiPanel.onSend = { [weak self] in
            guard let self else { return }
            self.send()
        }

        [textInput, emojiButton].forEach(inputContentView.addSubview)

        emojiPanel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.bottom.equalToSuperview()
            make.height.equalTo(emojiPanelHeight + safeAreaInsets.bottom)
        }
        keyboardPlaceholderView.snp.makeConstraints { make in make.edges.equalTo(emojiPanel) }
        inputBar.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.bottom.equalTo(safeAreaLayoutGuide.snp.bottom).offset(-Constants.keyboardGap)
            make.height.greaterThanOrEqualTo(Constants.inputHeight)
        }
        inputContentView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(Constants.horizontalInset)
            make.top.bottom.equalToSuperview().inset(10)
        }
        textInput.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Constants.textLeading)
            make.top.bottom.equalToSuperview().inset(6)
            make.trailing.equalTo(emojiButton.snp.leading).offset(-8)
        }
        emojiButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-10)
            make.centerY.equalToSuperview()
            make.size.equalTo(Constants.emojiButtonSize)
        }
        updateTextState()
    }

    private func insertEmoji(_ emoji: BarrageEmoji) {
        guard textInput.markedTextRange == nil else { return }
        let currentText = textInput.text ?? ""
        let selection = textInput.selectedRange
        guard let selectedRange = Range(selection, in: currentText) else { return }
        let selectedLength = BarrageEmojiConverter.visibleLength(String(currentText[selectedRange]))
        guard BarrageEmojiConverter.visibleLength(currentText) - selectedLength < Constants.characterLimit else {
            textInput.onLimitExceeded?()
            return
        }
        guard
            let attachment = BarrageEmojiConverter.makeAttachment(
                for: emoji, font: textInput.font ?? CommentComposerStyle.inputFont)
        else { return }

        let insertion = NSMutableAttributedString(attributedString: attachment)
        insertion.addAttributes(textInput.typingAttributes, range: NSRange(location: 0, length: insertion.length))
        let content = NSMutableAttributedString(attributedString: textInput.attributedText)
        content.replaceCharacters(in: selection, with: insertion)
        textInput.attributedText = content
        textInput.selectedRange = NSRange(location: selection.location + insertion.length, length: 0)
        textInput.finishProgrammaticEdit()
    }

    private func deleteFromInput() {
        guard textInput.markedTextRange == nil else { return }
        let location = textInput.selectedRange.location
        if textInput.selectedRange.length == 0, location > 0,
            textInput.attributedText.attribute(.attachment, at: location - 1, effectiveRange: nil) != nil
        {
            textInput.textStorage.deleteCharacters(in: NSRange(location: location - 1, length: 1))
            textInput.selectedRange = NSRange(location: location - 1, length: 0)
            textInput.finishProgrammaticEdit()
        } else {
            textInput.deleteBackward()
        }
    }

    private func updateTextState() {
        let text = BarrageEmojiConverter.serialize(textInput.attributedText).trimmingCharacters(
            in: .whitespacesAndNewlines)
        emojiPanel.isSendEnabled = !text.isEmpty
        emojiPanel.isDeleteEnabled = textInput.attributedText.length > 0
    }

    @objc private func toggleInputMode() { setInputMode(inputMode == .keyboard ? .emoji : .keyboard) }

    private func setInputMode(_ mode: InputMode, forceRender: Bool = false) {
        let shouldRender = forceRender || inputMode != mode
        inputMode = mode
        if shouldRender { renderInputMode() }
        switch mode {
        case .keyboard: textInput.becomeFirstResponder()
        case .emoji: textInput.resignFirstResponder()
        }
    }

    private func renderInputMode() {
        let isEmojiMode = inputMode == .emoji
        emojiButton.isSelected = isEmojiMode
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            [weak self] in
            guard let self else { return }
            self.keyboardPlaceholderView.alpha = isEmojiMode ? 0 : 1
        }
        if isEmojiMode {
            inputBar.snp.updateConstraints { make in
                make.bottom.equalTo(safeAreaLayoutGuide.snp.bottom).offset(-emojiPanelHeight - Constants.keyboardGap)
            }
        }
        setNeedsLayout()
    }

    private func stopAnimations() {
        keyboardPlaceholderView.layer.removeAllAnimations()
        inputBar.layer.removeAllAnimations()
        emojiPanel.layer.removeAllAnimations()
        emojiButton.isSelected = inputMode == .emoji
        keyboardPlaceholderView.alpha = inputMode == .emoji ? 0 : 1
    }

    @objc private func send() {
        guard textInput.markedTextRange == nil else { return }
        let text = BarrageEmojiConverter.serialize(textInput.attributedText).trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            setInputMode(.keyboard)
            return
        }
        onSend?(text)
        textInput.setContent("")
        updateTextState()
        dismiss()
    }

    @objc func dismiss() {
        guard !isHidden else { return }
        inputMode = .keyboard
        stopAnimations()
        isHidden = true
        textInput.resignFirstResponder()
        onPresentationChanged?(false)
    }

    @objc private func keyboardChanged(_ notification: Notification) {
        guard !isHidden, inputMode == .keyboard,
            let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let window = window
        else { return }

        let localFrame = convert(frame, from: window.screen.coordinateSpace)
        let overlap = max(0, safeAreaLayoutGuide.layoutFrame.maxY - localFrame.minY)
        if overlap > 0 {
            emojiPanelHeight = overlap
            emojiPanel.snp.updateConstraints { make in make.height.equalTo(emojiPanelHeight + safeAreaInsets.bottom) }
        }
        inputBar.snp.updateConstraints { make in
            make.bottom.equalTo(safeAreaLayoutGuide.snp.bottom).offset(-overlap - Constants.keyboardGap)
        }

        let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        let curveRaw = notification.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 7
        let options: UIView.AnimationOptions = [
            UIView.AnimationOptions(rawValue: curveRaw << 16), .beginFromCurrentState, .allowUserInteraction,
        ]
        UIView.animate(withDuration: duration, delay: 0, options: options) { [weak self] in
            guard let self else { return }
            self.superview?.layoutIfNeeded()
        }
    }
}

private enum CommentComposerStyle {
    static let containerBackground = UIColor(red: 0.965, green: 0.965, blue: 0.973, alpha: 1)
    static let inputBackground = UIColor(red: 0.94, green: 0.94, blue: 0.95, alpha: 1)
    static let textForeground = UIColor.black.withAlphaComponent(0.9)
    static let placeholderForeground = UIColor.black.withAlphaComponent(0.4)
    static let cursor = LiveTheme.Color.brandBlue
    static let inputFont = UIFont.systemFont(ofSize: 14, weight: .regular)
}
