import Foundation
import UIKit
import SnapKit
import Kingfisher

public enum ChatAvatarSize {
    case xxs, xs, s, m, l, xl, xxl

    public var size: CGFloat {
        switch self {
        case .xxs: return 16
        case .xs: return 24
        case .s: return 32
        case .m: return 40
        case .l: return 48
        case .xl: return 64
        case .xxl: return 96
        }
    }

    public var placeholderFontSize: CGFloat {
        switch self {
        case .xxs: return 10
        case .xs: return 12
        case .s: return 14
        case .m: return 16
        case .l: return 18
        case .xl: return 28
        case .xxl: return 36
        }
    }

    public var roundedRectCornerRadius: CGFloat {
        switch self {
        case .xxs, .xs, .s, .m, .l: return MetricsScheme.avatarRadius
        case .xl, .xxl: return MetricsScheme.avatarRadius * 1.5
        }
    }
}

public final class ChatAvatarView: UIView {
    private let imageView = UIImageView()

    private var displayedAvatarURL: String?
    private var avatarRequestGeneration = 0
    private var isLoadingAvatar = false
    private var fallbackName = ""

    private let textLabel = UILabel()

    // MARK: - Init

    public convenience init(size: ChatAvatarSize, isRound: Bool) {
        let radius = isRound ? size.size / 2 : size.roundedRectCornerRadius
        self.init(cornerRadius: radius, fontSize: size.placeholderFontSize)
    }

    public init(cornerRadius: CGFloat = MetricsScheme.avatarRadius, fontSize: CGFloat = 16) {
        super.init(frame: .zero)
        backgroundColor = TUIChatKitTheme.colors.bgColorAvatar
        layer.cornerRadius = cornerRadius
        layer.masksToBounds = true

        imageView.contentMode = .scaleAspectFill
        imageView.isHidden = true
        textLabel.font = .systemFont(ofSize: fontSize, weight: .medium)
        textLabel.textColor = TUIChatKitTheme.colors.textColorPrimary
        textLabel.textAlignment = .center

        addSubview(imageView)
        addSubview(textLabel)
        imageView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        textLabel.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Configure

    public func configure(avatarURL: String?, fallbackName: String) {
        self.fallbackName = fallbackName
        let urlString = avatarURL ?? ""
        if !urlString.isEmpty, urlString == displayedAvatarURL,
           isLoadingAvatar || (!imageView.isHidden && imageView.image != nil) {
            return
        }
        avatarRequestGeneration += 1
        isLoadingAvatar = false
        imageView.kf.cancelDownloadTask()
        if urlString.isEmpty {
            showTextAvatar(name: fallbackName)
        } else {
            loadImageAvatar(urlString: urlString)
        }
    }

    func reset() {
        avatarRequestGeneration += 1
        isLoadingAvatar = false
        fallbackName = ""
        imageView.kf.cancelDownloadTask()
        imageView.image = nil
        displayedAvatarURL = nil
        imageView.isHidden = true
        textLabel.text = nil
        textLabel.isHidden = false
    }

    // MARK: - Private

    private func showTextAvatar(name: String) {
        imageView.isHidden = true
        imageView.image = nil
        displayedAvatarURL = nil
        textLabel.isHidden = false
        textLabel.text = name.first.map { String($0).uppercased() } ?? ""
    }

    private func loadImageAvatar(urlString: String) {
        let generation = avatarRequestGeneration
        textLabel.isHidden = true
        imageView.isHidden = false
        displayedAvatarURL = urlString
        isLoadingAvatar = true
        imageView.kf.setImage(with: URL(string: urlString)) { [weak self] result in
            guard let self, self.avatarRequestGeneration == generation else { return }
            self.isLoadingAvatar = false
            switch result {
            case .success:
                self.imageView.isHidden = false
                self.textLabel.isHidden = true
            case .failure:
                self.showTextAvatar(name: self.fallbackName)
            }
        }
    }
}