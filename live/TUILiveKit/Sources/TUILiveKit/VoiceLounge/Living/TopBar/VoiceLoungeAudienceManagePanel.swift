import AtomicXCore
import Combine
import ImSDK_Plus
import SnapKit
import UIKit

final class VoiceLoungeAudienceManagePanel: BottomSheetView {
    private let liveID: String
    private let item: AudienceListPanel.Item
    private lazy var store = LiveAudienceStore.create(liveID: liveID)

    private var isMuted = false
    private var isFollowing = false
    private var cancellables = Set<AnyCancellable>()

    private let nameLabel = UILabel()
    private let followButton = IconButton(iconName: .followIcon)
    private let muteButton = IconButton(iconName: "livekit_voicelounge_audience_mute_comment")
    private let kickButton = IconButton(iconName: "livekit_voicelounge_audience_kick", tint: PanelStyle.destructiveTint)
    private lazy var buttonsStack = UIStackView(arrangedSubviews: [followButton, muteButton, kickButton])

    override var sheetHeight: CGFloat {
        PanelStyle.topInset + PanelStyle.nameHeight + PanelStyle.gap + PanelStyle.buttonHeight
            + PanelStyle.bottomPadding + safeAreaInsets.bottom
    }

    init(liveID: String, item: AudienceListPanel.Item) {
        self.liveID = liveID
        self.item = item
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        render()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func sheetWillPresent() {
        cancellables.removeAll()
        let userID = item.id
        store.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self else { return }
            self.isMuted = state.messageBannedUserList.contains { $0.userID == userID }
            self.renderMute()
        }.store(in: &cancellables)
        checkFollowType()
    }

    override func sheetDidDismiss() {
        super.sheetDidDismiss()
        cancellables.removeAll()
    }

    private func setupViews() {
        contentView.addSubview(nameLabel)
        contentView.addSubview(buttonsStack)
    }

    private func setupConstraints() {
        nameLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(PanelStyle.topInset)
            make.leading.trailing.equalToSuperview().inset(24)
            make.height.equalTo(PanelStyle.nameHeight)
        }
        buttonsStack.snp.makeConstraints { make in
            make.top.equalTo(nameLabel.snp.bottom).offset(PanelStyle.gap)
            make.centerX.equalToSuperview()
            make.height.equalTo(PanelStyle.buttonHeight)
        }
        [followButton, muteButton, kickButton].forEach { button in
            button.snp.makeConstraints { make in make.width.equalTo(PanelStyle.buttonWidth) }
        }
    }

    private func setupStyles() {
        nameLabel.textColor = .white
        nameLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        nameLabel.textAlignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail
        buttonsStack.axis = .horizontal
        buttonsStack.alignment = .top
        buttonsStack.distribution = .equalSpacing
        buttonsStack.spacing = PanelStyle.buttonSpacing
    }

    private func setupBindings() {
        followButton.onTap = { [weak self] in self?.toggleFollow() }
        muteButton.onTap = { [weak self] in self?.toggleMute() }
        kickButton.onTap = { [weak self] in self?.handleKick() }
    }

    private var displayName: String {
        let rawName = item.name.isEmpty ? item.id : item.name
        return rawName.count > 15 ? String(rawName.prefix(15)) + "…" : rawName
    }

    private func render() {
        nameLabel.text = displayName
        kickButton.title = .audienceKick
        renderMute()
        renderFollow()
    }

    private func renderMute() { muteButton.title = isMuted ? .audienceUnmute : .audienceMute }

    private func renderFollow() {
        followButton.title = isFollowing ? .playerUnfollow : .playerFollow
        followButton.setIcon(named: isFollowing ? .followedIcon : .followIcon)
    }

    private func toggleMute() {
        let target = !isMuted
        let name = displayName
        dismiss()
        store.disableSendMessage(userID: item.id, isDisable: target) { result in
            Task { @MainActor in
                guard case .success = result else { return }
                LiveToast.show(target ? .audienceMutedToast(name) : .audienceUnmutedToast(name))
            }
        }
    }

    private func handleKick() {
        store.kickUserOutOfRoom(userID: item.id, completion: nil)
        dismiss()
    }

    private func toggleFollow() {
        let target = !isFollowing
        let succ: V2TIMFollowOperationResultListSucc = { [weak self] _ in
            DispatchQueue.main.async {
                self?.isFollowing = target
                self?.renderFollow()
            }
        }
        let fail: V2TIMFail = { code, message in
            LiveKitLog.error(
                "[VoiceLounge] audience follow failed target=\(target) code=\(code) message=\(message ?? "")")
        }
        if target {
            V2TIMManager.sharedInstance()?.followUser(userIDList: [item.id], succ: succ, fail: fail)
        } else {
            V2TIMManager.sharedInstance()?.unfollowUser(userIDList: [item.id], succ: succ, fail: fail)
        }
    }

    private func checkFollowType() {
        V2TIMManager.sharedInstance()?.checkFollowType(
            userIDList: [item.id],
            succ: { [weak self] results in
                DispatchQueue.main.async {
                    guard let self, let type = results?.first?.followType else { return }
                    self.isFollowing =
                        type == .FOLLOW_TYPE_IN_MY_FOLLOWING_LIST || type == .FOLLOW_TYPE_IN_BOTH_FOLLOWERS_LIST
                    self.renderFollow()
                }
            }, fail: nil)
    }
}

private enum PanelStyle {
    static let topInset: CGFloat = 24
    static let nameHeight: CGFloat = 22
    static let gap: CGFloat = 28
    static let buttonHeight: CGFloat = 82
    static let buttonWidth: CGFloat = 64
    static let buttonSpacing: CGFloat = 54
    static let circleSize: CGFloat = 56
    static let glyphSize: CGFloat = 24
    static let bottomPadding: CGFloat = 20
    static let destructiveTint = UIColor(red: 1.0, green: 0.36, blue: 0.42, alpha: 1)
}

private final class IconButton: UIControl {
    var onTap: (() -> Void)?
    var title: String? {
        get { titleLabel.text }
        set { titleLabel.text = newValue }
    }

    private let circle = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()

    init(iconName: String, tint: UIColor = UIColor.white.withAlphaComponent(0.9)) {
        super.init(frame: .zero)
        setIcon(named: iconName)
        iconView.tintColor = tint
        iconView.isUserInteractionEnabled = false
        circle.backgroundColor = VoiceLoungeColor.overlaySoft
        circle.isUserInteractionEnabled = false
        circle.layer.cornerRadius = PanelStyle.circleSize / 2
        addSubview(circle)
        circle.addSubview(iconView)
        titleLabel.font = .systemFont(ofSize: 12)
        titleLabel.textColor = tint
        titleLabel.textAlignment = .center
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)
        circle.snp.makeConstraints { make in
            make.top.centerX.equalToSuperview()
            make.size.equalTo(PanelStyle.circleSize)
        }
        iconView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(PanelStyle.glyphSize)
        }
        titleLabel.snp.makeConstraints { make in
            make.top.equalTo(circle.snp.bottom).offset(8)
            make.leading.trailing.bottom.equalToSuperview()
        }
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }

    func setIcon(named name: String) {
        iconView.image = LiveKitResources.image(named: name)?.withRenderingMode(.alwaysTemplate)
    }

    @objc private func handleTap() { onTap?() }
}

private extension String {
    static let followIcon = "livekit_voicelounge_audience_follow"
    static let followedIcon = "livekit_voicelounge_audience_followed"
    static var playerFollow: String { LiveKitResources.localizedString("tuilivekit.player.follow") }
    static var playerUnfollow: String { LiveKitResources.localizedString("tuilivekit.player.unfollow") }
    static var audienceMute: String { LiveKitResources.localizedString("tuilivekit.voiceroom.audience.mute") }
    static var audienceUnmute: String { LiveKitResources.localizedString("tuilivekit.voiceroom.audience.unmute") }
    static var audienceKick: String { LiveKitResources.localizedString("tuilivekit.voiceroom.audience.kick") }
    static func audienceMutedToast(_ name: String) -> String {
        LiveKitResources.localizedFormat("tuilivekit.voiceroom.audience.muted_toast", name)
    }
    static func audienceUnmutedToast(_ name: String) -> String {
        LiveKitResources.localizedFormat("tuilivekit.voiceroom.audience.unmuted_toast", name)
    }
}
