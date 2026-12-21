import SnapKit
import UIKit

/// 语聊房礼物面板的「魔音卡」页（设计稿 1 / 2）。
///
/// 三张卡按后台礼物名对上角色立绘：卡面是立绘，右上角会员皇冠、左下角「试听」胶囊；
/// 卡下方是角色名与金币数，点卡选中后才出现「赠送」（后台价格不变，只把前台的礼物名换成角色名）。
/// 三张卡等宽横排、不做翻页：产品只上架这三张。
@MainActor final class VoiceLoungeGiftCardPage: GiftPanelExtraPage {
    /// 卡片顺序固定为设计稿给定的三张：撒娇女、男主播、霸道总裁。
    private static let cardRoleIDs = ["sajiaonv", "nanzhubo", "badaozongcai"]
    private static let hotCategoryID = "livekit_voicelounge_voice_card_hot"

    let title = LiveKitResources.localizedString("tuilivekit.voicelounge.card.tab")
    let isVisible = true
    var skin = VoiceLoungeSkin.defaultSkin { didSet { cards.forEach { $0.applySkin(skin) } } }
    var canSend: (() -> Bool)?
    private var isReceptionPaused = false
    private var hasActiveCard = false

    func setCardSendState(paused: Bool, hasActiveCard: Bool) {
        guard isReceptionPaused != paused || self.hasActiveCard != hasActiveCard else { return }
        isReceptionPaused = paused
        self.hasActiveCard = hasActiveCard
        cards.forEach { $0.setCardSendState(paused: paused, hasActiveCard: hasActiveCard) }
    }

    func canSendGift() -> Bool { canSend?() ?? true }

    private var cards: [GiftCardView] = []
    private var gifts: [GiftSendPanelView.GiftItem] = []
    private var previewingRoleID = ""

    /// 后台分类归组：魔音卡礼物已单独成页，从各分类剔除；剩下的分类若多于两个，
    /// 除最后一个（炫酷高能）外并成「热门」。只看分类顺序，不硬编码后台分类名。
    func arrange(_ categories: [GiftSendPanelView.GiftCategoryGroup]) -> [GiftSendPanelView.GiftCategoryGroup] {
        gifts = categories.flatMap { $0.gifts }.filter { AIVoice.isCardGift($0.name) }
        bindGifts()
        let rest = categories.compactMap { category -> GiftSendPanelView.GiftCategoryGroup? in
            let list = category.gifts.filter { !AIVoice.isCardGift($0.name) }
            return list.isEmpty
                ? nil : GiftSendPanelView.GiftCategoryGroup(id: category.id, name: category.name, gifts: list)
        }
        guard rest.count > 2, let last = rest.last else { return rest }
        let hot = GiftSendPanelView.GiftCategoryGroup(
            id: Self.hotCategoryID, name: LiveKitResources.localizedString("tuilivekit.voicelounge.card.hot"),
            gifts: rest.dropLast().flatMap { $0.gifts })
        return [hot, last]
    }

    func makeView(onSend: @escaping (GiftSendPanelView.GiftItem) -> Void) -> UIView {
        stopPreview()
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6
        row.distribution = .fillEqually
        row.alignment = .top
        cards = Self.cardRoleIDs.map { roleID in
            let card = GiftCardView(roleID: roleID, skin: skin)
            card.setCardSendState(paused: isReceptionPaused, hasActiveCard: hasActiveCard)
            card.onTrial = { [weak self] id in self?.preview(id) }
            card.onSelect = { [weak self] id in self?.select(id) }
            card.onSend = onSend
            row.addArrangedSubview(card)
            return card
        }
        bindGifts()
        let container = UIView()
        container.addSubview(row)
        row.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(12)
            make.top.equalToSuperview()
        }
        return container
    }

    func release() { stopPreview() }

    /// 同一时间只选中一张卡；面板每次重建本页都回到未选中。
    private func select(_ roleID: String) { cards.forEach { $0.setChosen($0.roleID == roleID) } }

    private func bindGifts() {
        for card in cards {
            let roleIndex = AIVoice.catalog.firstIndex { $0.id == card.roleID }
            card.bind(gifts.first { AIVoice.cardRoleIndex($0.name) == roleIndex })
        }
    }

    private func preview(_ roleID: String) {
        let wasPreviewing = previewingRoleID == roleID
        stopPreview()
        guard !wasPreviewing else { return }
        previewingRoleID = roleID
        cards.first { $0.roleID == roleID }?.setPreviewing(true)
        let started = VoiceChangerPreviewClip.shared.play(roleID: roleID) { [weak self] in
            guard let self, self.previewingRoleID == roleID else { return }
            self.stopPreview()
        }
        if !started { stopPreview() }
    }

    private func stopPreview() {
        guard !previewingRoleID.isEmpty else { return }
        previewingRoleID = ""
        cards.forEach { $0.setPreviewing(false) }
        VoiceChangerPreviewClip.shared.stop()
    }
}

/// 单张卡：立绘（右上皇冠、左下试听）+ 卡下两行。
/// 未选中只为立绘描灰边；选中为立绘描白边并在底部加柔光。
/// 卡下保留两行：选中后金币价移到原角色名一行，第二行显示「赠送」。
private final class GiftCardView: UIView {
    private static let ratio: CGFloat = 1.3
    private static let inset: CGFloat = 4
    private static let sendHeight: CGFloat = 22
    private static let idleFaceBorder = UIColor(red: 0x34 / 255, green: 0x36 / 255, blue: 0x3D / 255, alpha: 1)
    private static let faceGlow = UIColor(red: 0.62, green: 0.43, blue: 1, alpha: 1)
    private static let crownColor = UIColor(red: 1, green: 0.824, blue: 0.247, alpha: 1)
    private static let gold = [
        UIColor(red: 1, green: 0.886, blue: 0.631, alpha: 1), UIColor(red: 0.878, green: 0.698, blue: 0.369, alpha: 1),
    ]
    private let isPremium: Bool

    var onTrial: ((String) -> Void)?
    var onSelect: ((String) -> Void)?
    var onSend: ((GiftSendPanelView.GiftItem) -> Void)?
    let roleID: String

    private var gift: GiftSendPanelView.GiftItem?
    private var isReceptionPaused = false
    private var hasActiveCard = false
    private var isChosen = false
    private var isPreviewing = false
    private var skin: VoiceLoungeSkin
    private let face = UIView()
    private let bottomGlow = CAGradientLayer()
    private let portrait = UIImageView()
    private let crown = UIImageView()
    private let trialButton = UIButton(type: .custom)
    private let sendButton = GradientPillButton()
    private var sendGradient: CAGradientLayer { sendButton.gradient }
    private let nameLabel = UILabel()
    private let priceStack = UIStackView()
    private let coinDot = UIView()
    private let priceLabel = UILabel()
    private var priceInNameRow: Constraint?
    private var priceInSendRow: Constraint?

    init(roleID: String, skin: VoiceLoungeSkin) {
        self.roleID = roleID
        self.skin = skin
        let voice = AIVoice.catalog.first { $0.id == roleID }
        let premium = voice?.access == .member
        isPremium = premium
        super.init(frame: .zero)

        bottomGlow.type = .radial
        bottomGlow.startPoint = CGPoint(x: 0.5, y: 0.5)
        bottomGlow.endPoint = CGPoint(x: 1, y: 1)
        bottomGlow.colors = [
            Self.faceGlow.withAlphaComponent(0.55).cgColor, Self.faceGlow.withAlphaComponent(0).cgColor,
        ]
        layer.addSublayer(bottomGlow)

        face.layer.cornerRadius = 16
        face.layer.borderWidth = 2
        face.backgroundColor = UIColor(red: 0.1, green: 0.08, blue: 0.13, alpha: 1)
        face.clipsToBounds = true
        addSubview(face)

        portrait.contentMode = .scaleAspectFill
        portrait.clipsToBounds = true
        portrait.image = voice.flatMap { LiveKitResources.image(named: $0.coverName) }
        face.addSubview(portrait)

        crown.image = VoiceChangerStyle.crownImage(pointSize: 18, color: Self.crownColor)
        crown.contentMode = .scaleAspectFit
        crown.isHidden = !premium
        crown.layer.shadowColor = UIColor.black.cgColor
        crown.layer.shadowOpacity = 0.45
        crown.layer.shadowRadius = 2
        crown.layer.shadowOffset = CGSize(width: 0, height: 1)
        face.addSubview(crown)

        trialButton.titleLabel?.font = .systemFont(ofSize: 11, weight: .medium)
        trialButton.layer.cornerRadius = 11
        trialButton.clipsToBounds = true
        trialButton.layer.borderWidth = 1
        trialButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 9, bottom: 0, right: 9)
        trialButton.setTitleColor(.white, for: .normal)
        trialButton.addTarget(self, action: #selector(tapTrial), for: .touchUpInside)
        face.addSubview(trialButton)

        nameLabel.text = voice?.name
        nameLabel.font = .systemFont(ofSize: 14, weight: .medium)
        nameLabel.textColor = UIColor.white.withAlphaComponent(0.6)
        nameLabel.textAlignment = .center
        addSubview(nameLabel)

        coinDot.backgroundColor = GiftPanelStyle.coin
        coinDot.layer.cornerRadius = 5
        priceStack.axis = .horizontal
        priceStack.alignment = .center
        priceStack.spacing = 4
        priceStack.isUserInteractionEnabled = false
        priceStack.addArrangedSubview(coinDot)
        priceStack.addArrangedSubview(priceLabel)
        addSubview(priceStack)

        sendGradient.startPoint = CGPoint(x: 0, y: 0.5)
        sendGradient.endPoint = CGPoint(x: 1, y: 0.5)
        sendButton.layer.cornerRadius = Self.sendHeight / 2
        sendButton.clipsToBounds = true
        sendButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        sendButton.titleLabel?.adjustsFontSizeToFitWidth = true
        sendButton.titleLabel?.minimumScaleFactor = 0.8
        sendButton.setTitleColor(premium ? UIColor(red: 0.23, green: 0.14, blue: 0.03, alpha: 1) : .white, for: .normal)
        sendButton.setTitleColor(LiveTheme.Color.text(.secondary), for: .disabled)
        sendButton.addTarget(self, action: #selector(tapSend), for: .touchUpInside)
        addSubview(sendButton)

        setupConstraints()
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapCard)))
        applySkin(skin)
        setChosen(false)
        bind(nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupConstraints() {
        face.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview().inset(Self.inset)
            make.height.equalTo(face.snp.width).multipliedBy(Self.ratio)
        }
        portrait.snp.makeConstraints { $0.edges.equalToSuperview() }
        crown.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(8)
            make.trailing.equalToSuperview().offset(-8)
            make.size.equalTo(18)
        }
        trialButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(6)
            make.bottom.equalToSuperview().offset(-6)
            make.height.equalTo(22)
        }
        nameLabel.snp.makeConstraints { make in
            make.top.equalTo(face.snp.bottom).offset(6)
            make.leading.trailing.equalToSuperview().inset(Self.inset)
            make.height.equalTo(20)
        }
        // 第二行是固定高的「赠送」槽：未选中时金币价居中放在槽里，选中时金币价上移到名字行，槽里换成赠送。
        sendButton.snp.makeConstraints { make in
            make.top.equalTo(nameLabel.snp.bottom).offset(2)
            make.leading.trailing.equalToSuperview().inset(8)
            make.height.equalTo(Self.sendHeight)
            make.bottom.equalToSuperview().offset(-6)
        }
        coinDot.snp.makeConstraints { $0.size.equalTo(10) }
        priceStack.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            priceInNameRow = make.centerY.equalTo(nameLabel).constraint
            priceInSendRow = make.centerY.equalTo(sendButton).constraint
        }
        priceInNameRow?.deactivate()
    }

    func bind(_ gift: GiftSendPanelView.GiftItem?) {
        self.gift = gift
        priceLabel.text = gift.map { "\($0.coins)" } ?? ""
        renderSendButton()
    }

    func setCardSendState(paused: Bool, hasActiveCard: Bool) {
        isReceptionPaused = paused
        self.hasActiveCard = hasActiveCard
        renderSendButton()
    }

    private func renderSendButton() {
        let key: String
        if isReceptionPaused {
            key = "tuilivekit.voicelounge.card.reception_paused_button"
        } else {
            key = hasActiveCard ? "tuilivekit.voicelounge.card.queue_button" : "tuilivekit.voicelounge.card.send"
        }
        sendButton.setTitle(LiveKitResources.localizedString(key), for: .normal)
        sendButton.isEnabled = !isReceptionPaused && gift != nil
        sendGradient.isHidden = isReceptionPaused
        sendButton.backgroundColor = isReceptionPaused ? Self.idleFaceBorder : .clear
        sendButton.alpha = !isReceptionPaused && gift == nil ? 0.5 : 1
    }

    func applySkin(_ skin: VoiceLoungeSkin) {
        self.skin = skin
        sendGradient.colors = (isPremium ? Self.gold : [skin.deep, skin.mid, skin.light]).map(\.cgColor)
        updateSelectionColors()
        setPreviewing(isPreviewing)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let faceFrame = face.frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bottomGlow.frame = CGRect(x: faceFrame.minX, y: faceFrame.maxY - 18, width: faceFrame.width, height: 42)
        CATransaction.commit()
    }

    private func updateSelectionColors() {
        face.layer.borderColor = (isChosen ? UIColor.white : Self.idleFaceBorder).cgColor
        bottomGlow.isHidden = !isChosen
    }

    func setChosen(_ chosen: Bool) {
        isChosen = chosen
        updateSelectionColors()
        nameLabel.isHidden = chosen
        sendButton.isHidden = !chosen
        priceLabel.font = chosen ? .systemFont(ofSize: 13, weight: .semibold) : .systemFont(ofSize: 11)
        priceLabel.textColor = chosen ? .white : UIColor.white.withAlphaComponent(0.35)
        if chosen {
            priceInSendRow?.deactivate()
            priceInNameRow?.activate()
        } else {
            priceInNameRow?.deactivate()
            priceInSendRow?.activate()
        }
    }

    func setPreviewing(_ previewing: Bool) {
        isPreviewing = previewing
        trialButton.backgroundColor =
            previewing ? skin.mid.withAlphaComponent(0.82) : UIColor.black.withAlphaComponent(0.42)
        trialButton.layer.borderColor = skin.textStrong.withAlphaComponent(previewing ? 0.85 : 0.65).cgColor
        trialButton.setTitleColor(previewing ? .white : skin.textStrong, for: .normal)
        let key = previewing ? "tuilivekit.voicelounge.card.trial_stop" : "tuilivekit.voicelounge.card.trial"
        trialButton.setTitle(LiveKitResources.localizedString(key), for: .normal)
    }

    @objc private func tapTrial() { onTrial?(roleID) }

    @objc private func tapCard() { if !isChosen { onSelect?(roleID) } }

    @objc private func tapSend() {
        guard !isReceptionPaused, let gift else { return }
        onSend?(gift)
    }
}

/// 渐变胶囊按钮：渐变层跟随按钮自身布局。按钮嵌在卡面里，外层卡片布局时按钮尺寸尚未确定，不能在外层同步。
private final class GradientPillButton: UIButton {
    let gradient = CAGradientLayer()

    init() {
        super.init(frame: .zero)
        layer.insertSublayer(gradient, at: 0)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        CATransaction.commit()
    }
}
