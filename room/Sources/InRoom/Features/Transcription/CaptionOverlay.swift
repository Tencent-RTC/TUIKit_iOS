import UIKit
import SnapKit
import Combine
import AtomicXCore

public final class CaptionOverlay: UIView {

    var onShowTranscriptList: (() -> Void)?

    private let cardView = UIView()
    private let rowsContainer = UIStackView()
    private var rowViews: [CaptionRowView] = []
    private let closeButton = UIButton(type: .custom)
    private var storeCancellables = Set<AnyCancellable>()
    private let roomID: String
    private var isTranscriptionRunning = false

    public init(roomID: String) {
        self.roomID = roomID
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { applyTheme() }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        applyTheme()
    }

    func prepareForReuse() {
        storeCancellables.removeAll()
        rowViews.forEach { $0.hide() }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        cardView.layer.shadowPath = UIBezierPath(roundedRect: cardView.bounds, cornerRadius: 12).cgPath
    }

    private func setupViews() {
        addSubview(cardView)
        cardView.addSubview(rowsContainer)
        cardView.addSubview(closeButton)
        for _ in 0..<2 {
            let row = CaptionRowView { [weak self] row in
                self?.hideRow(row)
            }
            rowViews.append(row)
            rowsContainer.addArrangedSubview(row)
        }
    }

    private func setupConstraints() {
        cardView.snp.makeConstraints {
            $0.top.equalToSuperview().inset(14)
            $0.bottom.equalToSuperview().inset(12)
            $0.leading.trailing.equalToSuperview().inset(9)
        }
        rowsContainer.snp.makeConstraints {
            $0.top.equalToSuperview().inset(10)
            $0.bottom.equalToSuperview().inset(11)
            $0.leading.trailing.equalToSuperview().inset(12)
        }
        closeButton.snp.makeConstraints {
            $0.top.equalToSuperview().offset(-4)
            $0.trailing.equalToSuperview().offset(4)
            $0.size.equalTo(44)
        }
        closeButton.imageView?.snp.makeConstraints { $0.size.equalTo(14) }
    }

    private func setupStyles() {
        clipsToBounds = true
        cardView.layer.cornerRadius = 12
        cardView.layer.borderWidth = 1
        cardView.layer.shadowOpacity = 1
        cardView.layer.shadowRadius = 12
        cardView.layer.shadowOffset = CGSize(width: 0, height: 8)
        rowsContainer.axis = .vertical
        rowsContainer.spacing = 7
        let closeImage = RoomKitResources.image(named:"roomkit_icon_close")?.withRenderingMode(.alwaysTemplate)
        closeButton.setImage(closeImage, for: .normal)
        closeButton.tintColor = .roomKitFgOnMediaMuted
        closeButton.accessibilityLabel = RoomKitResources.localizedString("roomkit_caption_close")
        isHidden = true
        applyTheme()
    }

    private func applyTheme() {
        cardView.backgroundColor = .roomKitCaptionOverlayBg
        cardView.layer.borderColor = UIColor.roomKitCaptionOverlayBorder.resolvedColor(with: traitCollection).cgColor
        cardView.layer.shadowColor = UIColor.roomKitCaptionOverlayShadow.resolvedColor(with: traitCollection).cgColor
    }

    private func setupBindings() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(showTranscript))
        addGestureRecognizer(tap)
        closeButton.addTarget(self, action: #selector(stopTranscription), for: .touchUpInside)
        let state = AITranscriberStore.create(roomID: roomID).state
        state.subscribe(StatePublisherSelector(keyPath: \TranscriberState.realtimeMessageList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] messages in
                self?.showMessages(messages)
            }
            .store(in: &storeCancellables)
        state.subscribe(StatePublisherSelector(keyPath: \TranscriberState.isTranscriptionRunning))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] running in
                self?.isTranscriptionRunning = running
                self?.updateVisibility()
            }
            .store(in: &storeCancellables)
    }

    @objc private func stopTranscription() {
        AITranscriberStore.create(roomID: roomID).stopTranscription { result in
            if case .failure(let error) = result {
                ErrorLocalized.showError(code: error.code, message: error.message)
            }
        }
    }

    @objc private func showTranscript() {
        onShowTranscriptList?()
    }

    private func showMessages(_ messages: [TranscriberMessage]) {
        var seenUserIds = Set<String>()
        let latestMessages = messages.reversed().filter { seenUserIds.insert($0.speakerUserId).inserted }.prefix(2)
        for message in latestMessages {
            let boundRow = rowViews.first(where: { $0.speakerUserId == message.speakerUserId })
            let emptyRow = rowViews.first(where: { !$0.hasMessage })
            let earliestRow = rowViews.min {
                ($0.messageTimestamp ?? Int64.min) < ($1.messageTimestamp ?? Int64.min)
            }
            (boundRow ?? emptyRow ?? earliestRow)?.bind(message: message, roomID: roomID)
        }
        updateVisibility()
    }

    private func updateVisibility() {
        isHidden = !isTranscriptionRunning || !rowViews.contains { $0.hasMessage }
    }

    private func hideRow(_ row: CaptionRowView) {
        row.hide()
        updateVisibility()
    }

}

private final class CaptionRowView: UIView {

    private(set) var speakerUserId: String?
    var hasMessage: Bool { boundMessage != nil }
    var messageTimestamp: Int64? { boundMessage?.timestamp }

    private let onTimeout: (CaptionRowView) -> Void
    private var boundMessage: TranscriberMessage?
    private var timeoutRunnable: DispatchWorkItem?
    private let avatar = RoomAvatar()
    private let name = UILabel()
    private let source = UILabel()
    private let translation = UILabel()
    private let loading = RoomLoadingDotsView()
    private let row = UIStackView()

    init(onTimeout: @escaping (CaptionRowView) -> Void) {
        self.onTimeout = onTimeout
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(message: TranscriberMessage, roomID: String) {
        if boundMessage?.timestamp == message.timestamp { return }
        let userId = message.speakerUserId
        speakerUserId = userId
        let speakerName = message.speakerUserName.isEmpty ? userId : message.speakerUserName
        avatar.text = speakerName
        name.text = speakerName
        source.text = message.sourceText
        let translationText = translatedText(message, roomID: roomID)
        let showTranslation = !translationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        translation.isHidden = !showTranslation
        translation.text = translationText
        loading.isHidden = message.isCompleted
        boundMessage = message
        isHidden = false
        scheduleTimeout()
    }

    func hide() {
        timeoutRunnable?.cancel()
        timeoutRunnable = nil
        boundMessage = nil
        speakerUserId = nil
        loading.isHidden = true
        isHidden = true
    }

    private func scheduleTimeout() {
        timeoutRunnable?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.onTimeout(self)
        }
        timeoutRunnable = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: workItem)
    }

    private func setupViews() {
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [name, loading, spacer])
        header.axis = .horizontal
        header.spacing = 6
        header.alignment = .center
        header.layoutMargins = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 28)
        header.isLayoutMarginsRelativeArrangement = true
        let content = UIStackView(arrangedSubviews: [header, source, translation])
        content.axis = .vertical
        content.spacing = 3
        row.addArrangedSubview(avatar)
        row.addArrangedSubview(content)
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 6
        addSubview(row)
    }

    private func setupConstraints() {
        row.snp.makeConstraints { $0.edges.equalToSuperview() }
        avatar.snp.makeConstraints { $0.size.equalTo(16) }
        name.snp.makeConstraints { $0.height.equalTo(16) }
        loading.snp.makeConstraints { $0.size.equalTo(CGSize(width: 15, height: 12)) }
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        loading.setContentHuggingPriority(.required, for: .horizontal)
    }

    private func setupStyles() {
        name.textColor = .roomKitCaptionName
        name.font = .systemFont(ofSize: 11, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        source.textColor = .roomKitFgOnMedia
        source.font = .systemFont(ofSize: 15)
        source.numberOfLines = 5
        source.lineBreakMode = .byTruncatingTail
        translation.textColor = .roomKitCaptionTranslation
        translation.font = .systemFont(ofSize: 12.75)
        translation.numberOfLines = 5
        translation.lineBreakMode = .byTruncatingTail
        loading.setDotColor(.roomKitCaptionTranscribing)
        isHidden = true
    }
}
