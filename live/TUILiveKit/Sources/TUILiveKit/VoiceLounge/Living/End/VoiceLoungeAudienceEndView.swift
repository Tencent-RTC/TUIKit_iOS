import AtomicXCore
import Kingfisher
import SnapKit
import UIKit
final class VoiceLoungeAudienceEndView: UIView {
    var onBack: (() -> Void)?
    var onSwipeUp: (() -> Void)? { didSet { swipeUpGesture.isEnabled = onSwipeUp != nil } }

    private lazy var swipeUpGesture = UISwipeGestureRecognizer(target: self, action: #selector(swipeUp))

    private let backButton = UIButton(type: .custom)
    private let backgroundView = UIImageView()
    private let titleLabel = UILabel()
    private let avatarRingView = UIView()
    private let avatarImageView = UIImageView()
    private let nameLabel = UILabel()
    private let nextHintLabel = UILabel()
    private let swipeArrowView = UIImageView()
    private let swipeHintLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = LiveTheme.Color.canvasBackground
        configureViews()
        configureConstraints()
        swipeUpGesture.direction = .up
        swipeUpGesture.isEnabled = false
        addGestureRecognizer(swipeUpGesture)
        isHidden = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { Task { @MainActor [avatarImageView] in avatarImageView.kf.cancelDownloadTask() } }

    func show(lounge: LoungeInfo, reason: String? = nil) {
        titleLabel.text =
            reason.flatMap { $0.isEmpty ? nil : $0 } ?? LiveKitResources.localizedString("tuilivekit.player.live_ended")
        nameLabel.text = lounge.ownerInfo.userName.isEmpty ? lounge.ownerInfo.userID : lounge.ownerInfo.userName
        avatarImageView.kf.setImage(
            with: URL(string: lounge.ownerInfo.avatarURL),
            placeholder: LiveKitResources.image(named: "livekit_livelist_default_avatar"))
        isHidden = false
        superview?.bringSubviewToFront(self)
    }

    private func configureViews() {
        backgroundView.image = LiveKitResources.image(named: "livekit_livelist_default_cover")
        backgroundView.contentMode = .scaleAspectFill
        backgroundView.clipsToBounds = true

        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 27, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail

        avatarRingView.backgroundColor = .white
        avatarRingView.layer.cornerRadius = 43
        avatarRingView.layer.masksToBounds = true

        avatarImageView.contentMode = .scaleAspectFill
        avatarImageView.clipsToBounds = true
        avatarImageView.image = LiveKitResources.image(named: "livekit_livelist_default_avatar")
        avatarImageView.layer.cornerRadius = 40

        nameLabel.textColor = .white
        nameLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail

        nextHintLabel.text = LiveKitResources.localizedString("tuilivekit.player.summary.next_live_hint")
        nextHintLabel.textColor = UIColor.white.withAlphaComponent(0.6)
        nextHintLabel.font = .systemFont(ofSize: 14)
        nextHintLabel.textAlignment = .center
        nextHintLabel.numberOfLines = 1

        swipeArrowView.image = LiveKitResources.image(named: "livekit_summary_swipe_arrow")?.withRenderingMode(
            .alwaysTemplate)
        swipeArrowView.tintColor = UIColor.white.withAlphaComponent(0.72)
        swipeArrowView.contentMode = .scaleAspectFit

        swipeHintLabel.text = LiveKitResources.localizedString("tuilivekit.player.summary.swipe_more")
        swipeHintLabel.textColor = UIColor.white.withAlphaComponent(0.66)
        swipeHintLabel.font = .systemFont(ofSize: 12)
        swipeHintLabel.textAlignment = .center
        swipeHintLabel.numberOfLines = 1

        backButton.setImage(LiveKitResources.image(named: "livekit_summary_back"), for: .normal)
        backButton.imageView?.contentMode = .scaleAspectFit
        backButton.accessibilityLabel = LiveKitResources.localizedString("tuilivekit.pusher.summary.back")
        backButton.addTarget(self, action: #selector(tapBack), for: .touchUpInside)

        [
            backgroundView, titleLabel, avatarRingView, avatarImageView, nameLabel, nextHintLabel, swipeArrowView,
            swipeHintLabel, backButton,
        ].forEach(addSubview)
    }

    private func configureConstraints() {
        backgroundView.snp.makeConstraints { $0.edges.equalToSuperview() }

        titleLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(114)
            make.height.equalTo(34)
            make.leading.trailing.equalToSuperview().inset(24)
        }
        avatarRingView.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(211)
            make.centerX.equalToSuperview()
            make.width.height.equalTo(86)
        }
        avatarImageView.snp.makeConstraints { make in
            make.center.equalTo(avatarRingView)
            make.width.height.equalTo(80)
        }
        nameLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(314)
            make.height.equalTo(28)
            make.leading.trailing.equalToSuperview().inset(24)
        }
        nextHintLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(349)
            make.height.equalTo(21)
            make.leading.trailing.equalToSuperview()
        }
        swipeHintLabel.snp.makeConstraints { make in
            make.bottom.equalToSuperview().offset(-58)
            make.height.equalTo(18)
            make.leading.trailing.equalToSuperview()
        }
        swipeArrowView.snp.makeConstraints { make in
            make.bottom.equalTo(swipeHintLabel.snp.top).offset(-5)
            make.centerX.equalToSuperview()
            make.width.height.equalTo(22)
        }
        backButton.snp.makeConstraints { make in
            make.top.equalTo(safeAreaLayoutGuide.snp.top).offset(8)
            make.leading.equalToSuperview().offset(12)
            make.size.equalTo(44)
        }
    }

    @objc private func tapBack() { onBack?() }
    @objc private func swipeUp() { onSwipeUp?() }
}
