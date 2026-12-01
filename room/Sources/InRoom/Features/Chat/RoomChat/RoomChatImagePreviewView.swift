import UIKit
import AtomicXCore

final class RoomChatImagePreviewView: UIScrollView {

    private let imageView = UIImageView()
    private var lastLayoutSize: CGSize = .zero

    init(payload: ImageMessagePayload) {
        super.init(frame: .zero)
        setupViews()
        setupStyles()
        loadImage(payload)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { delegate = nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastLayoutSize else { return }
        lastLayoutSize = bounds.size
        imageView.frame = CGRect(origin: .zero, size: bounds.size)
        contentSize = bounds.size
    }

    private func setupViews() {
        addSubview(imageView)
    }

    private func setupStyles() {
        backgroundColor = .roomKitBgSurface
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 5
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        imageView.backgroundColor = .clear
        imageView.contentMode = .scaleAspectFit
    }

    private func loadImage(_ payload: ImageMessagePayload) {
        let paths = [payload.originalImagePath, payload.largeImagePath, payload.thumbImagePath].compactMap { $0 }
        if let path = paths.first(where: { FileManager.default.fileExists(atPath: $0) }),
            let image = UIImage(contentsOfFile: path)
        {
            display(image)
            return
        }
        let urls = [payload.originalImageURL, payload.largeImageURL, payload.thumbImageURL]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
        loadRemoteImage(urls, index: 0)
    }

    private func loadRemoteImage(_ urls: [String], index: Int) {
        guard urls.indices.contains(index) else { return }
        RoomImageLoader.load(url: urls[index]) { [weak self] image in
            guard let self else { return }
            if let image {
                self.display(image)
            } else {
                self.loadRemoteImage(urls, index: index + 1)
            }
        }
    }

    private func display(_ image: UIImage) {
        zoomScale = 1
        imageView.image = image
        setNeedsLayout()
    }
}

extension RoomChatImagePreviewView: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
}
