import Foundation
import UIKit
import SnapKit
import Kingfisher

final class MediaZoomCell: UICollectionViewCell {
    static let reuseID = "MediaZoomCell"

    private static let minimumZoomScale: CGFloat = 1

    private static let maximumZoomScale: CGFloat = 3

    private static let playButtonSize: CGFloat = 60

    private static let playIconPointSize: CGFloat = 60

    private static let imageElementType = 0

    private static let videoElementType = 1

    var onImageTap: (() -> Void)?

    var onPlayVideo: (() -> Void)?

    var onDownloadVideo: (() -> Void)?

    internal var onRefreshImageSources: (() -> ImageElement?)?
    private var element: ImageElement?
    private var imageGeneration = 0
    private var imageTask: DownloadTask?
    private var thumbnailTask: DownloadTask?
    private var imageRetryWork: DispatchWorkItem?
    private var imageRetryCount = 0
    private var displayedSource: String?
    private var displayedSourceRank = Int.max
    private var isLoadingImage = false
    private static let imageRetryDelays: [TimeInterval] = [0.4, 1, 2]

    private var isDownloading = false

    private let scrollView = UIScrollView()

    private let imageView = UIImageView()

    private let playButton = UIButton(type: .custom)

    private let spinner = UIActivityIndicatorView(style: .large)

    var displayedImage: UIImage? {
        return imageView.image
    }

    // MARK: - Init

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Configure

    func configure(element: ImageElement, isDownloading: Bool) {
        let previous = self.element
        self.element = element
        self.isDownloading = isDownloading
        guard previous != element else {
            updateVideoControls(element: element, isDownloading: isDownloading)
            return
        }
        cancelImageLoading()
        if previous?.messageID != element.messageID || previous?.type != element.type {
            imageView.image = nil
            displayedSource = nil
            scrollView.setZoomScale(Self.minimumZoomScale, animated: false)
        }
        displayedSourceRank = displayedSource.flatMap { element.imageSources.firstIndex(of: $0) } ?? Int.max
        imageRetryCount = 0
        isLoadingImage = true
        updateVideoControls(element: element, isDownloading: isDownloading)
        loadThumbnail(at: 0, generation: imageGeneration)
        loadPreferredImage(at: 0, generation: imageGeneration)
    }

    deinit {
        imageTask?.cancel()
        thumbnailTask?.cancel()
        imageRetryWork?.cancel()
    }

    // MARK: - Reuse

    override func prepareForReuse() {
        super.prepareForReuse()
        scrollView.setZoomScale(Self.minimumZoomScale, animated: false)
        cancelImageLoading()
        element = nil
        imageView.image = nil
        displayedSource = nil
        displayedSourceRank = Int.max
        playButton.isHidden = true
        spinner.stopAnimating()
        onImageTap = nil
        onPlayVideo = nil
        onDownloadVideo = nil
        onRefreshImageSources = nil
    }

    private func buildUI() {
        contentView.backgroundColor = .clear

        scrollView.delegate = self
        scrollView.minimumZoomScale = Self.minimumZoomScale
        scrollView.maximumZoomScale = Self.maximumZoomScale
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true

        playButton.tintColor = .white
        spinner.color = .white
        spinner.hidesWhenStopped = true

        contentView.addSubview(scrollView)
        scrollView.addSubview(imageView)
        contentView.addSubview(playButton)
        contentView.addSubview(spinner)

        scrollView.snp.makeConstraints { $0.edges.equalToSuperview() }
        imageView.snp.makeConstraints { $0.edges.equalToSuperview(); $0.size.equalTo(scrollView) }
        playButton.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.height.equalTo(Self.playButtonSize)
        }
        spinner.snp.makeConstraints { $0.center.equalToSuperview() }

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        contentView.addGestureRecognizer(tap)
        playButton.addTarget(self, action: #selector(handlePlayButton), for: .touchUpInside)
    }

    internal func cancelImageLoading() {
        imageGeneration += 1
        imageTask?.cancel()
        thumbnailTask?.cancel()
        imageRetryWork?.cancel()
        imageTask = nil
        thumbnailTask = nil
        imageRetryWork = nil
        isLoadingImage = false
    }

    private func imageSource(for path: String) -> Source {
        if let url = URL(string: path), url.scheme == "http" || url.scheme == "https" {
            return .network(KF.ImageResource(downloadURL: url))
        }
        let url = URL(string: path).flatMap { $0.isFileURL ? $0 : nil } ?? URL(fileURLWithPath: path)
        return .provider(LocalFileImageDataProvider(fileURL: url, cacheKey: path))
    }

    private func loadThumbnail(at index: Int, generation: Int) {
        guard generation == imageGeneration, let element, element.thumbnailSources.indices.contains(index) else { return }
        let path = element.thumbnailSources[index]
        thumbnailTask = KingfisherManager.shared.retrieveImage(with: imageSource(for: path)) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.imageGeneration == generation else { return }
                if case .success(let result) = result {
                    self.display(result.image, source: path)
                } else {
                    self.loadThumbnail(at: index + 1, generation: generation)
                }
            }
        }
    }

    private func loadPreferredImage(at index: Int, generation: Int) {
        guard generation == imageGeneration, let element else { return }
        guard element.imageSources.indices.contains(index) else {
            isLoadingImage = false
            updateVideoControls(element: element, isDownloading: isDownloading)
            scheduleImageRetry(generation: generation)
            return
        }
        let path = element.imageSources[index]
        imageTask = KingfisherManager.shared.retrieveImage(with: imageSource(for: path)) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.imageGeneration == generation, let element = self.element else { return }
                switch result {
                case .success(let result):
                    self.display(result.image, source: path)
                    self.isLoadingImage = false
                    self.updateVideoControls(element: element, isDownloading: self.isDownloading)
                    if index > 0 { self.scheduleImageRetry(generation: generation) }
                case .failure:
                    self.loadPreferredImage(at: index + 1, generation: generation)
                }
            }
        }
    }

    private func display(_ image: UIImage, source: String) {
        guard let element else { return }
        let rank = element.imageSources.firstIndex(of: source) ?? Int.max
        guard imageView.image == nil || rank <= displayedSourceRank else { return }
        displayedSource = source
        displayedSourceRank = rank
        imageView.image = image
        imageView.backgroundColor = .clear
        setNeedsLayout()
        if element.type == Self.imageElementType { spinner.stopAnimating(); playButton.isHidden = true }
    }

    private func scheduleImageRetry(generation: Int) {
        guard Self.imageRetryDelays.indices.contains(imageRetryCount) else { return }
        let delay = Self.imageRetryDelays[imageRetryCount]
        imageRetryCount += 1
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.imageGeneration == generation else { return }
            self.retryImage(resetCount: false)
        }
        imageRetryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func retryImage(resetCount: Bool) {
        let generation = imageGeneration
        if let refreshed = onRefreshImageSources?(), refreshed != element {
            configure(element: refreshed, isDownloading: isDownloading)
            return
        }
        guard generation == imageGeneration, let element else { return }
        cancelImageLoading()
        if resetCount { imageRetryCount = 0 }
        isLoadingImage = true
        updateVideoControls(element: element, isDownloading: isDownloading)
        loadThumbnail(at: 0, generation: imageGeneration)
        loadPreferredImage(at: 0, generation: imageGeneration)
    }

    private func updateVideoControls(element: ImageElement, isDownloading: Bool) {
        guard element.type == Self.videoElementType else {
            playButton.isHidden = isLoadingImage || imageView.image != nil
            if isLoadingImage, imageView.image == nil { spinner.startAnimating() } else { spinner.stopAnimating() }
            let configuration = UIImage.SymbolConfiguration(pointSize: Self.playIconPointSize)
            playButton.setImage(UIImage(systemName: "arrow.clockwise.circle", withConfiguration: configuration), for: .normal)
            return
        }
        if isDownloading {
            playButton.isHidden = true
            spinner.startAnimating()
            return
        }
        spinner.stopAnimating()
        playButton.isHidden = false
        let hasVideo = !(element.videoPath ?? "").isEmpty
        let iconName = hasVideo ? "play.circle.fill" : "arrow.down.circle.fill"
        let config = UIImage.SymbolConfiguration(pointSize: Self.playIconPointSize)
        playButton.setImage(UIImage(systemName: iconName, withConfiguration: config), for: .normal)
    }

    @objc private func handleTap() {
        guard let element = element else { return }
        if element.type == Self.imageElementType {
            if imageView.image != nil { onImageTap?() } else if !isLoadingImage { retryImage(resetCount: true) }
        } else {
            triggerVideoAction(element: element)
        }
    }

    @objc private func handlePlayButton() {
        guard let element else { return }
        if element.type == Self.imageElementType {
            if !isLoadingImage { retryImage(resetCount: true) }
        } else {
            triggerVideoAction(element: element)
        }
    }

    private func triggerVideoAction(element: ImageElement) {
        if !(element.videoPath ?? "").isEmpty {
            onPlayVideo?()
        } else if !isDownloading {
            onDownloadVideo?()
        }
    }
}

// MARK: - UIScrollViewDelegate (缩放)

extension MediaZoomCell: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        return imageView
    }
}
