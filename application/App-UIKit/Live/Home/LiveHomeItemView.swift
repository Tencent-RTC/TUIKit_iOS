import AtomicXCore
import Kingfisher
import UIKit

struct LiveHomeCardTransitionSource {
    let frameInWindow: CGRect
    let visibleFrameInWindow: CGRect
    let cornerRadius: CGFloat
    let coverImage: UIImage?
    let backgroundColor: UIColor?
    let snapshot: UIView?
}

/// The new home card follows Ardot 5074:2155. The legacy list keeps its own presentation.
final class LiveHomeItemView: UICollectionViewCell {
    static let reuseIdentifier = "LiveHomeItemView"

    private let coverImageView = UIImageView()
    private let coverPlaceholderLabel = UILabel()
    private let gradientView = LiveHomeCoverGradientView()
    private let viewerCountLabel = UILabel()
    private let titleLabel = UILabel()
    private let avatarImageView = UIImageView()
    private let avatarPlaceholderLabel = UILabel()
    private let ownerLabel = UILabel()
    private var imageRequestID = UUID()
    private var coverURL: URL?
    private var avatarURL: URL?
    private var isLoadingCover = false
    private var isLoadingAvatar = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureUI()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancelImageRequests()
        coverURL = nil
        avatarURL = nil
        coverImageView.image = nil
        avatarImageView.image = nil
        coverPlaceholderLabel.isHidden = false
        avatarPlaceholderLabel.isHidden = false
        accessibilityLabel = nil
    }

    func bind(_ liveInfo: LiveInfo, loadImages: Bool = true) {
        cancelImageRequests()
        coverURL = imageURL(liveInfo.coverURL)
        avatarURL = imageURL(liveInfo.liveOwner.avatarURL)
        let title = liveInfo.liveName.trimmingCharacters(in: .whitespacesAndNewlines)
        let ownerName = liveInfo.liveOwner.userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let owner = ownerName.isEmpty ? "home.live.unknown_host".localized : ownerName
        titleLabel.text = title.isEmpty ? "home.live.untitled".localized : title
        ownerLabel.text = owner
        viewerCountLabel.text = String(liveInfo.totalViewerCount)
        avatarPlaceholderLabel.text = String(owner.prefix(1)).uppercased()
        coverImageView.image = nil
        avatarImageView.image = nil
        coverPlaceholderLabel.isHidden = false
        avatarPlaceholderLabel.isHidden = false
        accessibilityLabel = [
            titleLabel.text ?? "", owner,
            String(format: "home.live.viewer_count".localized, String(liveInfo.totalViewerCount)),
        ].joined(separator: ", ")

        if loadImages { resumeImageRequests() }
    }

    func resumeImageRequests() {
        let requestID = imageRequestID
        if coverImageView.image == nil, !isLoadingCover, let url = coverURL {
            isLoadingCover = true
            coverImageView.kf.setImage(with: url, options: [.scaleFactor(UIScreen.main.scale)]) { [weak self] result in
                guard let self, self.imageRequestID == requestID else { return }
                self.isLoadingCover = false
                if case .success = result { self.coverPlaceholderLabel.isHidden = true }
            }
        }
        if avatarImageView.image == nil, !isLoadingAvatar, let url = avatarURL {
            isLoadingAvatar = true
            avatarImageView.kf.setImage(with: url, options: [.scaleFactor(UIScreen.main.scale)]) { [weak self] result in
                guard let self, self.imageRequestID == requestID else { return }
                self.isLoadingAvatar = false
                if case .success = result { self.avatarPlaceholderLabel.isHidden = true }
            }
        }
    }

    func cancelImageRequests() {
        imageRequestID = UUID()
        isLoadingCover = false
        isLoadingAvatar = false
        coverImageView.kf.cancelDownloadTask()
        avatarImageView.kf.cancelDownloadTask()
    }

    func transitionSource(visibleFrameInWindow: CGRect) -> LiveHomeCardTransitionSource? {
        guard let window else { return nil }
        layoutIfNeeded()
        return LiveHomeCardTransitionSource(
            frameInWindow: contentView.convert(contentView.bounds, to: window),
            visibleFrameInWindow: visibleFrameInWindow, cornerRadius: contentView.layer.cornerRadius,
            coverImage: coverImageView.image, backgroundColor: contentView.backgroundColor,
            snapshot: contentView.snapshotView(afterScreenUpdates: false))
    }

    private func imageURL(_ value: String) -> URL? {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http"
        else { return nil }
        return url
    }

    private func configureUI() {
        contentView.backgroundColor = UIColor(red: 0.16, green: 0.21, blue: 0.29, alpha: 1)
        contentView.layer.cornerRadius = 8
        contentView.clipsToBounds = true
        isAccessibilityElement = true
        accessibilityTraits = .button

        coverImageView.contentMode = .scaleAspectFill
        coverImageView.clipsToBounds = true
        coverPlaceholderLabel.text = "home.live.cover_unavailable".localized
        coverPlaceholderLabel.font = .systemFont(ofSize: 13)
        coverPlaceholderLabel.textColor = UIColor(white: 1, alpha: 0.55)
        coverPlaceholderLabel.textAlignment = .center
        coverPlaceholderLabel.numberOfLines = 2

        let liveDot = UIView()
        liveDot.backgroundColor = UIColor(red: 1, green: 0.22, blue: 0.27, alpha: 1)
        liveDot.layer.cornerRadius = 4
        viewerCountLabel.font = .systemFont(ofSize: 14)
        viewerCountLabel.textColor = .white
        let viewerStack = UIStackView(arrangedSubviews: [liveDot, viewerCountLabel])
        viewerStack.axis = .horizontal
        viewerStack.alignment = .center
        viewerStack.spacing = 5

        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.lineBreakMode = .byTruncatingTail
        ownerLabel.font = .systemFont(ofSize: 12)
        ownerLabel.textColor = UIColor(white: 1, alpha: 0.7)
        ownerLabel.lineBreakMode = .byTruncatingTail

        let avatarView = UIView()
        avatarView.backgroundColor = UIColor(white: 1, alpha: 0.15)
        avatarView.layer.cornerRadius = 10
        avatarView.clipsToBounds = true
        avatarImageView.contentMode = .scaleAspectFill
        avatarImageView.clipsToBounds = true
        avatarPlaceholderLabel.font = .systemFont(ofSize: 10, weight: .medium)
        avatarPlaceholderLabel.textColor = .white
        avatarPlaceholderLabel.textAlignment = .center
        [avatarImageView, avatarPlaceholderLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            avatarView.addSubview($0)
            NSLayoutConstraint.activate([
                $0.leadingAnchor.constraint(equalTo: avatarView.leadingAnchor),
                $0.trailingAnchor.constraint(equalTo: avatarView.trailingAnchor),
                $0.topAnchor.constraint(equalTo: avatarView.topAnchor),
                $0.bottomAnchor.constraint(equalTo: avatarView.bottomAnchor),
            ])
        }
        let ownerStack = UIStackView(arrangedSubviews: [avatarView, ownerLabel])
        ownerStack.axis = .horizontal
        ownerStack.alignment = .center
        ownerStack.spacing = 4
        let detailStack = UIStackView(arrangedSubviews: [titleLabel, ownerStack])
        detailStack.axis = .vertical
        detailStack.spacing = 6

        [coverImageView, coverPlaceholderLabel, gradientView, viewerStack, detailStack].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview($0)
        }
        [coverImageView, gradientView].forEach {
            NSLayoutConstraint.activate([
                $0.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
                $0.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
                $0.topAnchor.constraint(equalTo: contentView.topAnchor),
                $0.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            coverPlaceholderLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            coverPlaceholderLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            coverPlaceholderLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            viewerStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            viewerStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            viewerStack.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -8),
            viewerCountLabel.heightAnchor.constraint(equalToConstant: 20),
            liveDot.widthAnchor.constraint(equalToConstant: 8), liveDot.heightAnchor.constraint(equalToConstant: 8),
            detailStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            detailStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            detailStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            titleLabel.heightAnchor.constraint(equalToConstant: 21),
            avatarView.widthAnchor.constraint(equalToConstant: 20),
            avatarView.heightAnchor.constraint(equalToConstant: 20),
        ])
    }
}

private final class LiveHomeCoverGradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        guard let gradient = layer as? CAGradientLayer else { return }
        gradient.colors = [
            UIColor.black.withAlphaComponent(0.25).cgColor, UIColor.clear.cgColor, UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.68).cgColor,
        ]
        gradient.locations = [0, 0.35, 0.6, 1]
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
