import AtomicXCore
import Kingfisher
import UIKit

/// Ardot 5074:2240。纯展示容器，播放器及其生命周期由首页预览持有方管理。
final class LiveHomePreviewItemView: UICollectionViewCell {
    static let reuseIdentifier = "LiveHomePreviewItemView"
    let playerContainer = UIView()
    var onEnter: (() -> Void)?
    var videoCanvasSize: CGSize = .zero {
        didSet {
            guard videoCanvasSize != oldValue else { return }
            setNeedsLayout()
        }
    }
    var previewBottomInset: CGFloat = 0 {
        didSet {
            guard previewBottomInset != oldValue else { return }
            setNeedsLayout()
        }
    }

    private let coverImageView = UIImageView()
    private let placeholderLabel = UILabel()
    private let previewOverlay = UIView()
    private let canvasButton = UIButton(type: .custom)
    private let topGradient = CAGradientLayer()
    private let bottomGradient = CAGradientLayer()
    private let enterButton = UIButton(type: .custom)
    private let badgeLabel = UILabel()
    private let ownerLabel = UILabel()
    private let titleLabel = UILabel()
    private let viewerLabel = UILabel()
    private var coverURL: URL?
    private var requestID = UUID()
    private var isLoadingCover = false
    private var isJoining = false
    private var hasEnded = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureUI()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        setActive(false)
        coverURL = nil
        coverImageView.image = nil
        placeholderLabel.isHidden = false
        onEnter = nil
        videoCanvasSize = .zero
        previewBottomInset = 0
        setJoining(false)
        setEnded(false)
        setPlayerHidden(false)
        setPreviewHidden(false)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let canvas = CGRect(origin: .zero, size: videoCanvasSize == .zero ? contentView.bounds.size : videoCanvasSize)
        // Each preview clips its own covered area while the video keeps the same full-screen canvas on room entry.
        let overlayHeight = max(0, canvas.height - max(0, previewBottomInset))
        coverImageView.frame = canvas
        playerContainer.frame = canvas
        previewOverlay.frame = canvas
        canvasButton.frame = canvas
        placeholderLabel.frame = CGRect(x: 24, y: canvas.midY - 14, width: max(0, canvas.width - 48), height: 28)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        topGradient.frame = CGRect(x: 0, y: 0, width: canvas.width, height: max(120, safeAreaInsets.top + 73))
        bottomGradient.frame = CGRect(
            x: 0, y: max(0, overlayHeight - 242), width: canvas.width, height: min(242, overlayHeight))
        CATransaction.commit()
        let buttonWidth = min(226, max(0, canvas.width - 40))
        enterButton.frame = CGRect(
            x: (canvas.width - buttonWidth) / 2, y: overlayHeight - 220, width: buttonWidth, height: 46)
        let textWidth = max(0, canvas.width - 40)
        badgeLabel.frame = CGRect(
            x: 20, y: overlayHeight - 147,
            width: max(62, min(textWidth, ceil(badgeLabel.intrinsicContentSize.width) + 16)), height: 24)
        ownerLabel.frame = CGRect(x: 20, y: overlayHeight - 112, width: textWidth, height: 30)
        titleLabel.frame = CGRect(x: 20, y: overlayHeight - 75, width: textWidth, height: 24)
        viewerLabel.frame = CGRect(x: 20, y: overlayHeight - 41, width: textWidth, height: 22)
    }

    func bind(_ info: LiveInfo, loadImages: Bool) {
        let rawURL = URL(string: info.coverURL)
        let nextURL = ["http", "https"].contains(rawURL?.scheme?.lowercased() ?? "") ? rawURL : nil
        if nextURL != coverURL {
            cancelImageRequest()
            coverURL = nextURL
            coverImageView.image = nil
            placeholderLabel.isHidden = false
        }
        let name = info.liveOwner.userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = info.liveName.trimmingCharacters(in: .whitespacesAndNewlines)
        ownerLabel.text = "@" + (name.isEmpty ? "home.live.unknown_host".localized : name)
        titleLabel.text = title.isEmpty ? "home.live.untitled".localized : title
        viewerLabel.text = String(format: "home.live.preview.viewers".localized, String(info.totalViewerCount))
        canvasButton.accessibilityLabel = [ownerLabel.text, titleLabel.text].compactMap { $0 }.joined(separator: ", ")
        canvasButton.accessibilityHint = "home.live.preview.enter".localized
        setActive(loadImages)
    }

    func setActive(_ active: Bool) {
        if !active {
            cancelImageRequest()
        } else if coverImageView.image == nil, !isLoadingCover, let coverURL {
            isLoadingCover = true
            let currentRequest = requestID
            coverImageView.kf.setImage(with: coverURL, options: [.scaleFactor(UIScreen.main.scale)]) {
                [weak self] result in
                guard let self, self.requestID == currentRequest else { return }
                self.isLoadingCover = false
                if case .success = result { self.placeholderLabel.isHidden = true }
            }
        }
    }

    func seedCover(_ image: UIImage) {
        guard coverImageView.image == nil else { return }
        coverImageView.image = image
        placeholderLabel.isHidden = true
    }

    func setPreviewHidden(_ hidden: Bool) {
        previewOverlay.isHidden = hidden
        placeholderLabel.isHidden = hidden || coverImageView.image != nil
    }

    func setPlayerHidden(_ hidden: Bool) {
        // Grid entry keeps its original cover until the same player has the actual room controls ready.
        playerContainer.isHidden = hidden
    }

    func setJoining(_ joining: Bool) {
        isJoining = joining
        updatePresentation()
    }

    func setEnded(_ ended: Bool) {
        hasEnded = ended
        updatePresentation()
    }

    private func cancelImageRequest() {
        requestID = UUID()
        isLoadingCover = false
        coverImageView.kf.cancelDownloadTask()
    }

    private func updatePresentation() {
        let key = hasEnded ? "home.live.preview.ended" : "home.live.preview.enter"
        enterButton.setTitle(key.localized, for: .normal)
        enterButton.isEnabled = !isJoining && !hasEnded
        canvasButton.isEnabled = enterButton.isEnabled
        badgeLabel.text = (hasEnded ? "home.live.preview.ended" : "home.live.preview.live").localized
        badgeLabel.backgroundColor =
            hasEnded
            ? UIColor(white: 0.3, alpha: 0.9)
            : UIColor(red: CGFloat(232) / 255, green: CGFloat(59) / 255, blue: CGFloat(103) / 255, alpha: 1)
        setNeedsLayout()
    }

    private func configureUI() {
        contentView.backgroundColor = UIColor(red: 0.16, green: 0.21, blue: 0.29, alpha: 1)
        contentView.clipsToBounds = true
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.clipsToBounds = true
        contentView.addSubview(coverImageView)
        placeholderLabel.text = "home.live.preview.placeholder".localized
        placeholderLabel.font = .systemFont(ofSize: 14)
        placeholderLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        placeholderLabel.textAlignment = .center
        contentView.addSubview(placeholderLabel)
        contentView.addSubview(playerContainer)
        contentView.addSubview(previewOverlay)
        canvasButton.accessibilityIdentifier = "home.live.preview.canvas"
        canvasButton.addTarget(self, action: #selector(enter), for: .touchUpInside)
        previewOverlay.addSubview(canvasButton)

        topGradient.colors = [0.45, 0.38, 0.23, 0].map { UIColor.black.withAlphaComponent($0).cgColor }
        topGradient.locations = [0, 0.32, 0.72, 1]
        bottomGradient.colors = [0, 0.14, 0.22, 0.31, 0.44].map { UIColor.black.withAlphaComponent($0).cgColor }
        bottomGradient.locations = [0, 0.16, 0.44, 0.77, 1]
        for gradient in [topGradient, bottomGradient] {
            gradient.startPoint = CGPoint(x: 0.5, y: 0)
            gradient.endPoint = CGPoint(x: 0.5, y: 1)
            previewOverlay.layer.addSublayer(gradient)
        }

        enterButton.accessibilityIdentifier = "home.live.preview.enter"
        enterButton.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        enterButton.layer.cornerRadius = 23
        enterButton.layer.borderWidth = 1
        enterButton.layer.borderColor = UIColor.white.withAlphaComponent(0.30).cgColor
        enterButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        enterButton.setTitleColor(.white, for: .normal)
        enterButton.setTitleColor(UIColor.white.withAlphaComponent(0.75), for: .disabled)
        enterButton.addTarget(self, action: #selector(enter), for: .touchUpInside)
        previewOverlay.addSubview(enterButton)

        badgeLabel.layer.cornerRadius = 6
        badgeLabel.clipsToBounds = true
        badgeLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        badgeLabel.textAlignment = .center
        ownerLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        viewerLabel.font = .systemFont(ofSize: 13)
        for label in [badgeLabel, ownerLabel, titleLabel, viewerLabel] {
            label.textColor = .white
            label.lineBreakMode = .byTruncatingTail
            previewOverlay.addSubview(label)
        }
        viewerLabel.textColor = UIColor(
            red: CGFloat(214) / 255, green: CGFloat(211) / 255, blue: CGFloat(208) / 255, alpha: 1)
        updatePresentation()
    }

    @objc private func enter() {
        guard !isJoining, !hasEnded else { return }
        onEnter?()
    }
}
