import AtomicXCore
import Combine
import SnapKit
import UIKit

// MARK: - AI 变声 tab

/// 七个角色共用同一行试听和应用操作；右下角仍可播放角色预录样音。
final class VoiceChangerAITabView: UIView {
    var onAccentChange: (([UIColor]) -> Void)?
    var onTalkPress: ((VoiceTalkTarget) -> Void)?
    var onTalkRelease: (() -> Void)?
    var onTalkCancel: (() -> Void)?
    var isVoiceActionAllowed: (() -> Bool)?

    private var actionGeneration = UUID()
    private let catalog = AIVoice.catalog
    private let carouselIndices = AIVoice.carouselIndices
    private var currentIndex = AIVoice.index(of: AIVoice.defaultID)
    private var cancellable: AnyCancellable?
    private let coverFlow: VoiceCoverFlow
    private var isPlaying = false
    private let micButton = VoiceTalkButton()
    private let ctaButton = UIButton(type: .custom)
    private let ctaGradient = CAGradientLayer()

    static let contentHeight =
        Layout.coverFlowHeight + Layout.sectionGap + Layout.actionHeight + VoiceChangerStyle.footerBottomGap

    override init(frame: CGRect) {
        coverFlow = VoiceCoverFlow(voices: carouselIndices.map { AIVoice.catalog[$0] })
        super.init(frame: frame)
        setupViews()
        setupConstraints()
        setupBindings()
        selectIndex(currentIndex)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            cancellable = VoiceChangerStore.shared.changes.sink { [weak self] in
                guard let self else { return }
                self.renderCta()
            }
            renderCta()
        } else {
            cancellable = nil
            stopPlaying()
            micButton.reset()
        }
    }

    private func setupViews() {
        addSubview(coverFlow)
        addSubview(micButton)
        addSubview(ctaButton)
        ctaButton.titleLabel?.font = VoiceActionAppearance.font
        ctaButton.titleLabel?.adjustsFontSizeToFitWidth = true
        ctaButton.titleLabel?.minimumScaleFactor = 0.75
        ctaButton.setTitleColor(.white, for: .normal)
        ctaButton.layer.cornerRadius = Layout.actionHeight / 2
        ctaButton.clipsToBounds = true
        ctaGradient.startPoint = CGPoint(x: 0, y: 0.5)
        ctaGradient.endPoint = CGPoint(x: 1, y: 0.5)
        ctaButton.layer.insertSublayer(ctaGradient, at: 0)
    }

    private func setupConstraints() {
        coverFlow.snp.makeConstraints { make in make.top.leading.trailing.equalToSuperview() }
        micButton.snp.makeConstraints { make in
            make.top.equalTo(coverFlow.snp.bottom).offset(Layout.sectionGap)
            make.bottom.equalToSuperview().inset(VoiceChangerStyle.footerBottomGap)
            make.leading.equalToSuperview().offset(16)
            make.height.equalTo(Layout.actionHeight)
            make.width.equalTo(ctaButton).multipliedBy(VoiceActionAppearance.micWidthRatio)
        }
        ctaButton.snp.makeConstraints { make in
            make.leading.equalTo(micButton.snp.trailing).offset(10)
            make.trailing.equalToSuperview().inset(16)
            make.top.bottom.equalTo(micButton)
        }
    }

    private func setupBindings() {
        micButton.onPress = { [weak self] in
            guard let self, self.isVoiceActionAllowed?() == true, VoiceChangerAIEngine.canUseAI,
                self.carouselIndices.contains(self.currentIndex)
            else { return }
            self.invalidatePendingActions()
            self.stopPlaying()
            self.onTalkPress?(.ai(self.catalog[self.currentIndex]))
        }
        micButton.onRelease = { [weak self] in
            guard let self else { return }
            self.onTalkRelease?()
        }
        micButton.onCancel = { [weak self] in
            guard let self else { return }
            self.onTalkCancel?()
        }
        ctaButton.addTarget(self, action: #selector(tapCta), for: .touchUpInside)
        coverFlow.onSlot = { [weak self] slot in
            guard let self, self.carouselIndices.indices.contains(slot) else { return }
            self.selectIndex(self.carouselIndices[slot])
        }
        coverFlow.onPreviewTap = { [weak self] slot in
            guard let self else { return }
            self.tapPreview(at: slot)
        }
    }

    /// 试听当前角色的预置样音。
    private func tapPreview(at slot: Int) {
        guard isVoiceActionAllowed?() == true, carouselIndices.indices.contains(slot),
            carouselIndices[slot] == currentIndex
        else { return }
        if isPlaying {
            stopPlaying()
            return
        }
        isPlaying = true
        coverFlow.setPreviewing(slot: slot)
        let voice = catalog[currentIndex]
        let played = VoiceChangerPreviewClip.shared.play(roleID: voice.id) { [weak self] in
            guard let self else { return }
            self.stopPlaying()
        }
        if !played { stopPlaying() }
    }

    func stopPlaying() {
        guard isPlaying else { return }
        isPlaying = false
        coverFlow.setPreviewing(slot: nil)
        VoiceChangerPreviewClip.shared.stop()
    }

    private func selectIndex(_ index: Int) {
        stopPlaying()
        if currentIndex != index { invalidatePendingActions() }
        currentIndex = index
        let voice = catalog[index]
        onAccentChange?(voice.gradient)
        coverFlow.setFocus(voice)
        renderCta()
    }

    func renderModelAvailability() { renderCta() }

    private func renderCta() {
        let voice = catalog[currentIndex]
        let appliedVoice = VoiceChangerStore.shared.applied
        let applied = appliedVoice == .ai(voice)
        let usable = VoiceChangerAIEngine.canUseAI
        coverFlow.setApplied(appliedVoice)
        micButton.isEnabled = usable
        micButton.alpha = usable ? 1 : 0.45
        ctaButton.isEnabled = applied || usable
        ctaButton.setTitle(
            LiveKitResources.localizedString(
                applied ? "tuilivekit.voiceroom.voice.restore_original" : "tuilivekit.voiceroom.voice.use_voice"),
            for: .normal)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ctaGradient.colors = voice.gradient.map(\.cgColor)
        ctaGradient.isHidden = applied || !usable
        VoiceActionAppearance.setRestoreStyle(
            applied, on: ctaButton, fill: usable ? .clear : VoiceLoungeColor.overlaySoft)
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ctaGradient.frame = ctaButton.bounds
        CATransaction.commit()
    }

    private enum Layout {
        static let sectionGap: CGFloat = 10
        static let coverFlowHeight: CGFloat = 266 + sectionGap * 2
        static let actionHeight = VoiceActionAppearance.height
    }

    func invalidatePendingActions() { actionGeneration = UUID() }

    func cancelHold() { micButton.reset() }

    @objc private func tapCta() {
        guard isVoiceActionAllowed?() == true, catalog.indices.contains(currentIndex) else { return }
        let voice = catalog[currentIndex]
        if case .ai(let applied) = VoiceChangerStore.shared.applied, applied == voice {
            restore()
            return
        }
        guard VoiceChangerAIEngine.canUseAI else { return }
        let generation = actionGeneration
        VoiceChangerStore.shared.apply(.ai(voice), canApply: { [weak self] in self?.actionGeneration == generation }) {
            VoiceLoungeVoiceTuner.shared.clearCustom()
            LiveToast.show("已变声为「\(voice.name)」")
        }
    }

    private func restore() {
        invalidatePendingActions()
        VoiceChangerStore.shared.restoreOriginal()
        VoiceLoungeVoiceTuner.shared.clearCustom()
        LiveToast.show("已恢复原声")
    }
}

// MARK: - 基础变声 tab

/// 基础变声：调音盘只选择试听目标，主按钮才应用或恢复已生效的声音。
final class VoiceChangerBasicTabView: UIView {
    private enum BasicAction { case original, useVoice, restoreOriginal }

    /// 共振峰坐标变化 → 面板整体氛围底跟随（比盘内颜色更深）。
    var onAccentChange: (([UIColor]) -> Void)?
    var onTalkPress: ((VoiceTalkTarget) -> Void)?
    var onTalkRelease: (() -> Void)?
    var onTalkCancel: (() -> Void)?
    var isVoiceActionAllowed: (() -> Bool)?

    func cancelHold() { micButton.reset() }

    private static let customID = FormantPreset.custom.id
    /// 拖动松手 / 点击时，离图钉小于该距离（pt）自动吸附到该预设。
    private static let snapDistance: CGFloat = 24
    private static let ctaHeight = VoiceActionAppearance.height
    private let pinPresets = FormantPreset.cards
    private var point = CGPoint.zero
    private var selectedPreset: String? = customID
    private var cancellable: AnyCancellable?

    private let hintLabel = LiveText(.caption, tone: .tertiary)
    private let resetButton = UIButton(type: .custom)
    private let presetScroll = UIScrollView()
    private let presetStack = UIStackView()
    private var presetCards: [FormantPresetCard] = []
    private let pad = FormantPadView()
    private let micButton = VoiceTalkButton()
    private let ctaButton = UIButton(type: .custom)
    private let ctaGradient = CAGradientLayer()
    private var actionLeading: Constraint?
    private var originalLeading: Constraint?
    private var renderedAction: BasicAction?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
        setupConstraints()
        setupBindings()
        apply(point: .zero, preset: Self.customID, live: false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            // 「当前使用」来自 Store（AI Tab / 下麦都会改），主按钮据此重算。
            cancellable = VoiceChangerStore.shared.changes.sink { [weak self] in self?.renderCta() }
            renderCta()
            // 调音盘拖动点 = 自己的头像。
            pad.setKnobAvatar(url: LoginStore.shared.state.value.loginUserInfo?.avatarURL)
        } else {
            cancellable = nil
            micButton.reset()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ctaGradient.frame = ctaButton.bounds
        ctaGradient.cornerRadius = ctaButton.layer.cornerRadius
        CATransaction.commit()
    }

    private func setupViews() {
        hintLabel.text = "选一个预设，或拖动圆点捏出你的声音"
        hintLabel.numberOfLines = 0
        addSubview(hintLabel)

        resetButton.setTitle("重置", for: .normal)
        resetButton.setImage(VoiceActionAppearance.restoreIcon, for: .normal)
        resetButton.tintColor = UIColor.white.withAlphaComponent(0.85)
        resetButton.titleLabel?.font = VoiceLoungeFont.scaled(.systemFont(ofSize: 12))
        resetButton.setTitleColor(UIColor.white.withAlphaComponent(0.85), for: .normal)
        resetButton.setTitleColor(UIColor.white.withAlphaComponent(0.5), for: .highlighted)
        resetButton.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        resetButton.layer.cornerRadius = 12
        resetButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        resetButton.addTarget(self, action: #selector(tapReset), for: .touchUpInside)
        addSubview(resetButton)

        presetScroll.showsHorizontalScrollIndicator = false
        presetStack.axis = .horizontal
        presetStack.spacing = 10
        presetScroll.addSubview(presetStack)
        addSubview(presetScroll)
        ([FormantPreset.custom] + pinPresets).forEach { preset in
            let card = FormantPresetCard(preset: preset)
            card.onTap = { [weak self] in
                guard let self else { return }
                self.apply(point: preset.hasPortrait ? preset.point : self.point, preset: preset.id, live: true)
            }
            presetCards.append(card)
            presetStack.addArrangedSubview(card)
        }

        pad.applySkin(.defaultSkin)
        // 基础变声：渐变底 + 点阵 / 十字线 + 头像拖动点 + 带白环的预设图钉，和音效页区分。
        pad.useVoiceChangerStyle()
        addSubview(pad)
        pad.setPresetPins(
            pinPresets.map { preset in
                (
                    point: preset.point,
                    image: VoiceChangerArt.portrait(
                        named: preset.coverName, gradient: preset.gradient, size: CGSize(width: 40, height: 40)),
                    name: preset.name
                )
            })

        // 按住试说：只录当前调音盘的音调 · 共振峰（临时关掉 AI 音色），松手还原。
        micButton.onPress = { [weak self] in
            guard let self, self.isVoiceActionAllowed?() == true else { return }
            self.onTalkPress?(.basic(self.point))
        }
        micButton.onRelease = { [weak self] in self?.onTalkRelease?() }
        micButton.onCancel = { [weak self] in self?.onTalkCancel?() }
        addSubview(micButton)

        ctaButton.titleLabel?.font = VoiceActionAppearance.font
        ctaButton.titleLabel?.textAlignment = .center
        ctaButton.titleLabel?.adjustsFontSizeToFitWidth = true
        ctaButton.titleLabel?.minimumScaleFactor = 0.75
        ctaButton.setTitleColor(.white, for: .normal)
        ctaButton.layer.cornerRadius = Self.ctaHeight / 2
        ctaButton.clipsToBounds = true
        ctaGradient.startPoint = CGPoint(x: 0, y: 0.5)
        ctaGradient.endPoint = CGPoint(x: 1, y: 0.5)
        ctaButton.layer.insertSublayer(ctaGradient, at: 0)
        ctaButton.addTarget(self, action: #selector(tapCta), for: .touchUpInside)
        addSubview(ctaButton)
    }

    private func setupConstraints() {
        hintLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(4)
            make.leading.equalToSuperview().offset(18)
            make.trailing.lessThanOrEqualTo(resetButton.snp.leading).offset(-8)
        }
        resetButton.snp.makeConstraints { make in
            make.centerY.equalTo(hintLabel)
            make.trailing.equalToSuperview().inset(18)
        }
        presetScroll.snp.makeConstraints { make in
            make.top.equalTo(hintLabel.snp.bottom).offset(10)
            make.leading.trailing.equalToSuperview()
            make.height.equalTo(FormantPresetCard.size.height)
        }
        presetStack.snp.makeConstraints { make in
            make.top.bottom.equalToSuperview()
            make.leading.equalToSuperview().offset(18)
            make.trailing.equalToSuperview().inset(18)
            make.height.equalToSuperview()
        }
        // 调音盘不再 1:1：填满预设条与按钮之间的剩余高度（横向更宽、纵向更扁），
        // 面板总高与 AI tab 一致，切 tab 时不跳高。
        pad.snp.makeConstraints { make in
            make.top.equalTo(presetScroll.snp.bottom).offset(10)
            make.leading.trailing.equalToSuperview().inset(18)
            make.bottom.equalTo(micButton.snp.top).offset(-14)
        }
        micButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(16)
            make.width.equalTo(ctaButton).multipliedBy(VoiceActionAppearance.micWidthRatio)
            make.height.equalTo(Self.ctaHeight)
        }
        ctaButton.snp.makeConstraints { make in
            actionLeading = make.leading.equalTo(micButton.snp.trailing).offset(10).constraint
            make.centerY.equalTo(micButton)
            make.trailing.equalToSuperview().inset(16)
            make.bottom.equalToSuperview().inset(VoiceChangerStyle.footerBottomGap)
            make.height.equalTo(Self.ctaHeight)
        }
        originalLeading = ctaButton.snp.prepareConstraints { $0.leading.equalToSuperview().offset(16) }.first
    }

    private func setupBindings() {
        pad.onDrag = { [weak self] point in self?.apply(point: point, preset: Self.customID, live: true) }
        // 点图钉 = 选中该预设；拖动松手 / 单击后靠近图钉自动吸附。
        pad.onPinTap = { [weak self] index in self?.selectPin(at: index) }
        pad.onDragEnd = { [weak self] in
            guard let self, let index = self.pad.nearestPinIndex(within: Self.snapDistance) else { return }
            self.selectPin(at: index)
        }
        pad.onReset = { [weak self] in self?.tapReset() }
    }

    private func selectPin(at index: Int) {
        guard pinPresets.indices.contains(index) else { return }
        let preset = pinPresets[index]
        apply(point: preset.point, preset: preset.id, live: true)
    }

    private func apply(point: CGPoint, preset: String?, live: Bool) {
        self.point = point
        selectedPreset = preset
        presetCards.forEach { $0.setSelected($0.preset.id == preset) }
        if preset == Self.customID { presetCards.first?.updateCustomCover(point) }
        pad.place(point, isIdle: point == .zero, animated: live)
        let base = Self.baseColor(for: point)
        pad.setTint(base)
        // 面板氛围底用更深的同色（比盘内深一点）；压暗系数与 Android darken(c, 0.55f) 一致。
        onAccentChange?([base.darkened(0.55), base.darkened(0.55)])
        renderCta()
    }

    /// 盘内底色随坐标变化：横轴决定色相，纵轴微调亮度。`boost` 用于主按钮提亮。
    private static func baseColor(for point: CGPoint) -> UIColor {
        let hue = (point.x + 1) / 2
        return UIColor(hue: 0.62 + hue * 0.28, saturation: 0.72, brightness: 0.62 + point.y * 0.06, alpha: 1)
    }

    // MARK: CTA

    private var selectedPresetModel: FormantPreset? { pinPresets.first { $0.id == selectedPreset } }

    /// 当前调音盘位置是否就是 Store 里正在使用的声音。
    private func isCurrentApplied(_ applied: AppliedVoice) -> Bool {
        switch applied {
        case .basicPreset(let preset): return preset.id == selectedPreset
        case .custom(let saved):
            return selectedPreset == Self.customID && abs(saved.pitch - Double(point.x)) < 0.001
                && abs(saved.thickness - Double(point.y)) < 0.001
        case .original, .ai: return false
        }
    }

    private func basicAction(for applied: AppliedVoice) -> BasicAction {
        if point == .zero { return applied.isOriginal ? .original : .restoreOriginal }
        return isCurrentApplied(applied) ? .restoreOriginal : .useVoice
    }

    private func renderCta() {
        let applied = VoiceChangerStore.shared.applied
        for card in presetCards {
            if case .basicPreset(let preset) = applied {
                card.setUsing(preset.id == card.preset.id)
            } else {
                card.setUsing(card.preset.id == Self.customID && isCurrentApplied(applied))
            }
        }
        let action = basicAction(for: applied)
        guard renderedAction != action else { return }
        renderedAction = action
        let original = action == .original
        micButton.isHidden = original
        if original {
            actionLeading?.deactivate()
            originalLeading?.activate()
        } else {
            originalLeading?.deactivate()
            actionLeading?.activate()
        }
        ctaButton.isEnabled = !original
        let title: String
        switch action {
        case .original: title = LiveKitResources.localizedString("tuilivekit.voiceroom.voice.current_original")
        case .useVoice: title = LiveKitResources.localizedString("tuilivekit.voiceroom.voice.use_voice")
        case .restoreOriginal: title = LiveKitResources.localizedString("tuilivekit.voiceroom.voice.restore_original")
        }
        ctaButton.setTitle(title, for: .normal)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ctaGradient.colors = [UIColor(hex: 0x2343E7).cgColor, UIColor(hex: 0x4121A7).cgColor]
        ctaGradient.isHidden = action != .useVoice
        VoiceActionAppearance.setRestoreStyle(
            action == .restoreOriginal, on: ctaButton, fill: original ? UIColor.white.withAlphaComponent(0.14) : .clear)
        CATransaction.commit()
    }

    @objc private func tapReset() { apply(point: .zero, preset: Self.customID, live: true) }

    @objc private func tapCta() {
        guard isVoiceActionAllowed?() == true else { return }
        let store = VoiceChangerStore.shared
        switch basicAction(for: store.applied) {
        case .original: return
        case .restoreOriginal:
            store.restoreOriginal()
            VoiceLoungeVoiceTuner.shared.clearCustom()
            tapReset()
            LiveToast.show("已恢复原声")
            return
        case .useVoice: break
        }
        VoiceLoungeVoiceTuner.shared.applyCustom(point)
        if let preset = selectedPresetModel {
            store.apply(.basicPreset(preset))
            LiveToast.show("已变声为「\(preset.name)」")
        } else {
            let saved = SavedVoice(id: "live", name: "自定义", pitch: Double(point.x), thickness: Double(point.y))
            store.apply(.custom(saved))
            LiveToast.show("已变声为自定义声音")
        }
    }
}

// MARK: - 我的 tab

/// 我的 tab：当前声音卡（可恢复原声）+ 我保存的（可管理删除）+ 最近使用。
final class VoiceChangerMineTabView: UIView {
    var onGoBasic: (() -> Void)?
    private var cancellable: AnyCancellable?
    private var managing = false

    private let scrollView = UIScrollView()
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        scrollView.showsVerticalScrollIndicator = false
        addSubview(scrollView)
        scrollView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        stack.axis = .vertical
        stack.spacing = 16
        scrollView.addSubview(stack)
        stack.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(8)
            make.leading.equalToSuperview().offset(18)
            make.trailing.equalToSuperview().inset(18)
            make.bottom.equalToSuperview().inset(8)
            make.width.equalToSuperview().offset(-36)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            cancellable = VoiceChangerStore.shared.changes.sink { [weak self] in self?.render() }
            render()
        } else {
            cancellable = nil
        }
    }

    private func render() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let store = VoiceChangerStore.shared

        if !store.applied.isOriginal {
            stack.addArrangedSubview(sectionTitle("当前声音"))
            stack.addArrangedSubview(currentCard(store.applied))
        }

        let savedHeader = UIStackView()
        savedHeader.axis = .horizontal
        let savedTitle = sectionTitle("我保存的")
        savedHeader.addArrangedSubview(savedTitle)
        if !store.saved.isEmpty {
            let manage = UIButton(type: .system)
            manage.setTitle(managing ? "完成" : "管理", for: .normal)
            manage.setTitleColor(UIColor.white.withAlphaComponent(0.7))
            manage.titleLabel?.font = VoiceLoungeFont.scaled(.systemFont(ofSize: 13))
            manage.addTarget(self, action: #selector(toggleManage), for: .touchUpInside)
            let spacer = UIView()
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            savedHeader.addArrangedSubview(spacer)
            savedHeader.addArrangedSubview(manage)
        }
        stack.addArrangedSubview(savedHeader)

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 12
        scroll.addSubview(row)
        row.snp.makeConstraints { make in
            make.top.bottom.equalToSuperview()
            make.leading.trailing.equalToSuperview()
            make.height.equalToSuperview()
        }
        store.saved.forEach { saved in
            let cell = SavedVoiceCell(voice: saved, managing: managing)
            cell.onTap = { [weak self] in self?.applySaved(saved) }
            cell.onDelete = { [weak self] in
                VoiceChangerStore.shared.deleteSaved(id: saved.id)
                self?.render()
            }
            row.addArrangedSubview(cell)
        }
        let addCard = VoiceAddCell()
        addCard.onTap = { [weak self] in self?.onGoBasic?() }
        row.addArrangedSubview(addCard)
        stack.addArrangedSubview(scroll)
        scroll.snp.makeConstraints { make in make.height.equalTo(132) }

        stack.addArrangedSubview(sectionTitle("最近使用"))
        if store.recent.isEmpty {
            stack.addArrangedSubview(emptyLabel("最近用过的声音会出现在这里"))
        } else {
            let scroll = UIScrollView()
            scroll.showsHorizontalScrollIndicator = false
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = 10
            scroll.addSubview(row)
            row.snp.makeConstraints { make in
                make.top.bottom.leading.trailing.equalToSuperview()
                make.height.equalToSuperview()
            }
            store.recent.forEach { recent in
                let chip = recentChip(recent)
                row.addArrangedSubview(chip)
            }
            stack.addArrangedSubview(scroll)
            scroll.snp.makeConstraints { make in make.height.equalTo(36) }
        }
    }

    @objc private func toggleManage() {
        managing.toggle()
        render()
    }

    private func applySaved(_ saved: SavedVoice) {
        guard !managing else { return }
        VoiceChangerStore.shared.apply(.custom(saved))
        VoiceLoungeVoiceTuner.shared.applyCustom(CGPoint(x: saved.pitch, y: saved.thickness))
        LiveToast.show("已变声为「\(saved.name)」")
    }

    private func currentCard(_ voice: AppliedVoice) -> UIView {
        let card = UIView()
        card.backgroundColor = UIColor.white.withAlphaComponent(0.06)
        card.layer.cornerRadius = 14
        let cover = UIImageView()
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 10
        cover.image = voiceChangerThumbImage(for: voice)
        cover.backgroundColor = voiceChangerTint(for: voice).withAlphaComponent(0.4)
        card.addSubview(cover)
        let name = LiveText(.itemTitle, tone: .primary)
        name.text = voice.displayName
        let source = LiveText(.caption, tone: .tertiary)
        source.text = voice.sourceLabel
        card.addSubview(name)
        card.addSubview(source)
        let restore = UIButton(type: .system)
        restore.setTitle("恢复原声", for: .normal)
        restore.setTitleColor(.white, for: .normal)
        restore.titleLabel?.font = VoiceLoungeFont.scaled(.systemFont(ofSize: 13))
        restore.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        restore.layer.cornerRadius = 14
        restore.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        restore.addTarget(self, action: #selector(tapRestore), for: .touchUpInside)
        card.addSubview(restore)
        cover.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(10)
            make.top.bottom.equalToSuperview().inset(10)
            make.size.equalTo(56)
        }
        name.snp.makeConstraints { make in
            make.leading.equalTo(cover.snp.trailing).offset(12)
            make.top.equalTo(cover).offset(4)
        }
        source.snp.makeConstraints { make in
            make.leading.equalTo(name)
            make.top.equalTo(name.snp.bottom).offset(4)
        }
        restore.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(12)
            make.centerY.equalToSuperview()
        }
        return card
    }

    @objc private func tapRestore() {
        VoiceChangerStore.shared.restoreOriginal()
        VoiceLoungeVoiceTuner.shared.clearCustom()
        LiveToast.show("已恢复原声")
    }

    private func recentChip(_ recent: RecentVoice) -> UIView {
        let chip = VoicePillLabel(text: "\(recent.name)", selected: false)
        chip.isUserInteractionEnabled = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapRecent(_:)))
        chip.addGestureRecognizer(tap)
        chip.accessibilityHint = recent.source
        recentVoices.append(recent)
        chip.tag = recentVoices.count - 1
        return chip
    }

    private var recentVoices: [RecentVoice] = []

    @objc private func tapRecent(_ gesture: UITapGestureRecognizer) {
        guard let view = gesture.view, recentVoices.indices.contains(view.tag) else { return }
        let voice = recentVoices[view.tag].voice
        VoiceChangerStore.shared.apply(
            voice,
            onApplied: {
                switch voice {
                case .custom(let s): VoiceLoungeVoiceTuner.shared.applyCustom(CGPoint(x: s.pitch, y: s.thickness))
                case .basicPreset(let p): VoiceLoungeVoiceTuner.shared.applyCustom(p.point)
                default: VoiceLoungeVoiceTuner.shared.clearCustom()
                }
                LiveToast.show("已变声为「\(voice.displayName)」")
            })
    }

    private func sectionTitle(_ text: String) -> UIView {
        let label = LiveText(.body, tone: .secondary)
        label.text = text
        return label
    }

    private func emptyLabel(_ text: String) -> UIView {
        let label = LiveText(.caption, tone: .tertiary)
        label.text = text
        label.numberOfLines = 0
        return label
    }
}

// MARK: - Cover Flow

/// 3D Cover Flow 轮播：七个角色卡；居中卡 1:1，两侧卡 rotationY + 缩小 + 变暗。
final class VoiceCoverFlow: UIView, UIScrollViewDelegate {
    var onSlot: ((Int) -> Void)?
    var onPreviewTap: ((Int) -> Void)?

    private final class CarouselScrollView: UIScrollView {
        override func touchesShouldCancel(in view: UIView) -> Bool {
            // 手指从试听按钮起滑时，允许轮播接管触摸，而不是在松手时误播。
            view is UIButton || super.touchesShouldCancel(in: view)
        }
    }

    private let scrollView = CarouselScrollView()
    private let glowView = UIImageView()
    private let glowMask = CAGradientLayer()
    private let voices: [AIVoice]
    private var slotViews: [UIView] = []
    /// 卡高与 `VoiceChangerAITabView.Layout.coverFlowHeight` 中的卡高保持一致；尺寸与 Android 196×266 一致。
    private let cardSize = CGSize(width: 196, height: 266)
    /// 相邻卡步距 140、再往外每张 58，与 Android `step / step2` 相同。
    private let spacing: CGFloat = -56
    private let farStep: CGFloat = 58
    private enum Motion {
        case dragging(from: Int)
        case decelerating(to: Int)
        case animating(to: Int)
    }

    private var reported = -1
    private var centerSlot = 0
    private var motion: Motion?
    private var visiblePreviewSlot: Int?
    private var playingPreviewSlot: Int?
    private var lastLaidOutWidth: CGFloat = 0
    private var stride: CGFloat { cardSize.width + spacing }

    private var settledPreviewSlot: Int? {
        guard motion == nil, lastLaidOutWidth > 0, voices.indices.contains(centerSlot),
            abs(scrollView.contentOffset.x - offset(for: centerSlot).x) < 0.5
        else { return nil }
        return centerSlot
    }

    init(voices: [AIVoice]) {
        self.voices = voices
        super.init(frame: .zero)
        glowView.isUserInteractionEnabled = false
        glowView.contentMode = .scaleAspectFill
        glowMask.type = .radial
        glowMask.startPoint = CGPoint(x: 0.5, y: 0.5)
        glowMask.endPoint = CGPoint(x: 1, y: 1)
        glowMask.colors = [
            UIColor.white.cgColor, UIColor.white.withAlphaComponent(0.72).cgColor,
            UIColor.white.withAlphaComponent(0.3).cgColor, UIColor.clear.cgColor,
        ]
        glowMask.locations = [0, 0.32, 0.62, 1]
        glowView.layer.mask = glowMask
        addSubview(glowView)
        glowView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.equalTo(cardSize.width * 2.1)
            make.height.equalTo(cardSize.height * 1.5)
        }
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.decelerationRate = .fast
        scrollView.clipsToBounds = false
        scrollView.delegate = self
        addSubview(scrollView)
        scrollView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        voices.enumerated().forEach { index, voice in
            let card = VoiceCoverCard(voice: voice)
            card.onTap = { [weak self] in
                guard let self else { return }
                self.tapSlot(index)
            }
            card.onPreviewTap = { [weak self] in
                guard let self, self.settledPreviewSlot == index else { return }
                self.onPreviewTap?(index)
            }
            slotViews.append(card)
            scrollView.addSubview(card)
        }

    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 中心卡背后的虚化弥散底切换到指定角色。
    func setFocus(_ voice: AIVoice) {
        glowView.image = VoiceChangerArt.blurredPortrait(named: voice.coverName, gradient: voice.gradient)
    }

    func setApplied(_ applied: AppliedVoice) {
        for (voice, view) in zip(voices, slotViews) { (view as? VoiceCoverCard)?.setApplied(applied == .ai(voice)) }
    }

    /// 试听中的槽位在角色名旁显示音浪；传 nil 全部收起。
    func setPreviewing(slot: Int?) {
        guard slot != playingPreviewSlot else { return }
        if let previous = playingPreviewSlot { (slotViews[previous] as? VoiceCoverCard)?.setPreviewing(false) }
        playingPreviewSlot = slot
        if let slot { (slotViews[slot] as? VoiceCoverCard)?.setPreviewing(true) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glowMask.frame = glowView.bounds
        let inset = (bounds.width - cardSize.width) / 2
        scrollView.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        let scale = min(1, max(0, bounds.height - 8) / cardSize.height)
        let visibleCardSize = CGSize(width: cardSize.width * scale, height: cardSize.height * scale)
        slotViews.enumerated().forEach { slot, view in
            view.bounds.size = visibleCardSize
            view.center = CGPoint(x: CGFloat(slot) * stride + cardSize.width / 2, y: bounds.midY)
        }
        scrollView.contentSize = CGSize(
            width: CGFloat(max(0, slotViews.count - 1)) * stride + cardSize.width, height: bounds.height)
        if bounds.width > 0, bounds.width != lastLaidOutWidth {
            lastLaidOutWidth = bounds.width
            let slot: Int
            switch motion {
            case .decelerating(let target), .animating(let target): slot = target
            default: slot = centerSlot
            }
            settle(at: slot)
        }
        updateTransforms()
    }

    private func tapSlot(_ slot: Int) {
        guard motion == nil, slot != centerSlot else { return }
        // 3D 压缩会把第二张侧卡也带进可点区域；一次点按只向这一侧移动一格。
        scroll(to: centerSlot + (slot > centerSlot ? 1 : -1), animated: true)
    }

    func scroll(to slot: Int, animated: Bool) {
        guard slotViews.indices.contains(slot) else { return }
        layoutIfNeeded()
        let destination = offset(for: slot)
        if animated, abs(scrollView.contentOffset.x - destination.x) > 0.5 {
            motion = .animating(to: slot)
            updatePreviewButton()
            scrollView.setContentOffset(destination, animated: true)
        } else {
            settle(at: slot)
        }
    }

    private func offset(for slot: Int) -> CGPoint {
        CGPoint(x: CGFloat(slot) * stride - scrollView.contentInset.left, y: 0)
    }

    private func settle(at slot: Int) {
        motion = nil
        centerSlot = slot
        // 透视层级只影响绘制，重叠处也要优先命中居中卡的试听键。
        scrollView.bringSubviewToFront(slotViews[slot])
        let destination = offset(for: slot)
        if scrollView.contentOffset.x != destination.x || scrollView.contentOffset.y != destination.y {
            scrollView.setContentOffset(destination, animated: false)
        }
        updateTransforms()
        reportIfNeeded()
    }

    private func updatePreviewButton() {
        let slot = settledPreviewSlot
        guard slot != visiblePreviewSlot else { return }
        if let previous = visiblePreviewSlot { (slotViews[previous] as? VoiceCoverCard)?.setPreviewVisible(false) }
        visiblePreviewSlot = slot
        if let slot { (slotViews[slot] as? VoiceCoverCard)?.setPreviewVisible(true) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil, motion != nil {
            scrollView.setContentOffset(scrollView.contentOffset, animated: false)
            settle(at: centerSlot)
        }
    }

    private func pageValue() -> CGFloat { (scrollView.contentOffset.x + scrollView.contentInset.left) / stride }

    private func updateTransforms() {
        let page = pageValue()
        glowView.alpha = min(1, max(0, CGFloat(voices.count) - page))
        slotViews.enumerated().forEach { slot, card in
            let offset = CGFloat(slot) - page
            let distance = abs(offset)
            let sign: CGFloat = offset < 0 ? -1 : (offset > 0 ? 1 : 0)
            let near = min(distance, 1)
            // 与 Android CoverFlowStage 同一套排布：相邻卡步距 stride，再往外的卡收拢到 farStep；
            // 侧卡转 40°、缩到 0.75，远处再缩 0.07；透视距离对应 Android cameraDistance 8000 的实际效果。
            let shift = sign * max(distance - 1, 0) * (farStep - stride)
            let scale = 1 - near * 0.25 - max(min(distance, 2) - 1, 0) * 0.07
            var t = CATransform3DIdentity
            t.m34 = -1 / 450
            t = CATransform3DRotate(t, -sign * near * 40 * .pi / 180, 0, 1, 0)
            t = CATransform3DScale(t, scale, scale, 1)
            card.layer.transform = CATransform3DConcat(t, CATransform3DMakeTranslation(shift, 0, 0))
            card.layer.zPosition = -distance
            card.alpha = distance > 2.6 ? 0 : (distance > 2 ? (2.6 - distance) / 0.6 : 1)
            card.isUserInteractionEnabled = distance <= 2.2
            let focus = max(0, 1 - distance * 2)
            card.layer.borderWidth = 2
            card.layer.borderColor = UIColor.white.withAlphaComponent(0.9 * focus).cgColor
        }
        updatePreviewButton()
    }

    private func reportIfNeeded() {
        guard centerSlot != reported else { return }
        reported = centerSlot
        onSlot?(centerSlot)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { updateTransforms() }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        // 用户打断动画时仍从最后一张已确认居中的卡起步，旧完成回调不得再推进。
        motion = .dragging(from: centerSlot)
        updatePreviewButton()
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        guard case .dragging(let origin) = motion else { return }
        let projected = (targetContentOffset.pointee.x + scrollView.contentInset.left) / stride
        let first = max(0, origin - 1)
        let last = min(slotViews.count - 1, origin + 1)
        let slot = min(last, max(first, Int(projected.rounded())))
        motion = .decelerating(to: slot)
        targetContentOffset.pointee = offset(for: slot)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard !decelerate else { return }
        if case .decelerating(let slot) = motion {
            scroll(to: slot, animated: true)
        } else if case .dragging(let origin) = motion {
            scroll(to: origin, animated: true)
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard case .decelerating(let slot) = motion else { return }
        settle(at: slot)
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard case .animating(let slot) = motion, !scrollView.isDecelerating,
            abs(scrollView.contentOffset.x - offset(for: slot).x) < 0.5
        else { return }
        settle(at: slot)
    }
}

/// Cover Flow 单卡：立绘、底部名称、音色等级、粉钻和试听键。
final class VoiceCoverCard: UIControl {
    var onTap: (() -> Void)?
    var onPreviewTap: (() -> Void)?

    private let previewButton = UIButton(type: .custom)
    private let appliedBadge = VoiceTierBadge(
        text: LiveKitResources.localizedString("tuilivekit.voiceroom.voice.in_use"), color: UIColor(hex: 0x102B1D),
        colors: [UIColor(hex: 0x60DEA0), UIColor(hex: 0x3DDC84)])
    private let diamond = UIImageView(image: VoiceChangerArt.gemImage)
    private var diamondTop: Constraint?
    private let canPreview: Bool
    private let showsDiamond: Bool

    init(voice: AIVoice) {
        canPreview = VoiceChangerPreviewClip.hasClip(for: voice.id)
        showsDiamond = voice.tier.showsDiamond
        super.init(frame: .zero)
        layer.cornerRadius = 18
        clipsToBounds = true
        backgroundColor = voice.gradient.first ?? .darkGray

        let cover = UIImageView()
        cover.contentMode = .scaleAspectFill
        cover.image = VoiceChangerArt.portrait(named: voice.coverName, gradient: voice.gradient, size: cardSizeHint)
        cover.isUserInteractionEnabled = false
        addSubview(cover)
        cover.snp.makeConstraints { make in make.edges.equalToSuperview() }

        let scrim = GradientScrim()
        scrim.isUserInteractionEnabled = false
        addSubview(scrim)
        scrim.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalToSuperview().multipliedBy(0.5)
        }

        let name = LiveText(.pageTitle, tone: .primary, emphasized: true)
        name.text = voice.name
        name.isUserInteractionEnabled = false
        addSubview(name)
        name.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(14)
            make.bottom.equalToSuperview().inset(14)
        }

        isAccessibilityElement = false
        previewButton.isHidden = true
        previewButton.tintColor = .white
        previewButton.addTarget(self, action: #selector(tapPreview), for: .touchUpInside)
        addSubview(previewButton)
        previewButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(8)
            make.bottom.equalToSuperview().inset(4)
            make.size.equalTo(44)
        }
        setPreviewing(false)

        addSubview(wave)
        wave.snp.makeConstraints { make in
            make.leading.equalTo(name.snp.trailing).offset(8)
            make.trailing.lessThanOrEqualTo(previewButton.snp.leading).offset(-4)
            make.centerY.equalTo(name)
            make.size.equalTo(PreviewWaveView.size)
        }

        if voice.tier != .basic {
            let tag = VoiceTierBadge(tier: voice.tier)
            addSubview(tag)
            tag.snp.makeConstraints { make in make.top.leading.equalToSuperview().offset(10) }
        }
        if showsDiamond {
            diamond.contentMode = .scaleAspectFit
            diamond.isUserInteractionEnabled = false
            diamond.layer.shadowColor = UIColor.black.cgColor
            diamond.layer.shadowOpacity = 0.45
            diamond.layer.shadowRadius = 2
            diamond.layer.shadowOffset = CGSize(width: 0, height: 1)
            addSubview(diamond)
            diamond.snp.makeConstraints { make in
                diamondTop = make.top.equalToSuperview().offset(12).constraint
                make.trailing.equalToSuperview().inset(12)
                make.width.equalTo(15)
                make.height.equalTo(13)
            }
        }
        appliedBadge.isHidden = true
        addSubview(appliedBadge)
        appliedBadge.snp.makeConstraints { make in make.top.trailing.equalToSuperview().inset(10) }
        addTarget(self, action: #selector(tap), for: .touchUpInside)
    }

    private let cardSizeHint = CGSize(width: 196, height: 266)
    private let wave = PreviewWaveView()

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setApplied(_ applied: Bool) {
        appliedBadge.isHidden = !applied
        diamondTop?.update(offset: applied ? 36 : 12)
    }

    func setPreviewVisible(_ visible: Bool) { previewButton.isHidden = !(visible && canPreview) }

    /// 试听中显示暂停图标，并在角色名右侧显示音浪。
    func setPreviewing(_ previewing: Bool) {
        wave.setPlaying(previewing)
        previewButton.setImage(Self.playGlyph(playing: previewing), for: .normal)
        previewButton.accessibilityLabel = LiveKitResources.localizedString(
            previewing ? "tuilivekit.voiceroom.bgm.pause" : "tuilivekit.voicelounge.card.trial")
    }

    /// 沿用原试听键的实心白色字形。
    private static func playGlyph(playing: Bool) -> UIImage? {
        UIImage(systemName: playing ? "pause.fill" : "play.fill")?.withConfiguration(
            UIImage.SymbolConfiguration(pointSize: 12, weight: .black))
    }

    @objc private func tap() { onTap?() }
    @objc private func tapPreview() { onPreviewTap?() }
}

/// 试听音浪：四根白条由低到高（设计稿「..ıl」），播放时依次起伏，停止后隐藏。
private final class PreviewWaveView: UIView {
    static let size = CGSize(width: barWidth * 4 + barGap * 3, height: 14)
    private static let barWidth: CGFloat = 3
    private static let barGap: CGFloat = 2.5
    private static let restLevels: [CGFloat] = [0.3, 0.45, 0.7, 1]

    private let bars = (0..<4).map { _ in CALayer() }
    private var isPlaying = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        bars.forEach { bar in
            bar.backgroundColor = UIColor.white.cgColor
            bar.cornerRadius = Self.barWidth / 2
            bar.anchorPoint = CGPoint(x: 0.5, y: 1)
            layer.addSublayer(bar)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var x: CGFloat = 0
        bars.enumerated().forEach { index, bar in
            bar.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: bounds.height)
            bar.position = CGPoint(x: x + Self.barWidth / 2, y: bounds.height)
            bar.transform = CATransform3DMakeScale(1, Self.restLevels[index], 1)
            x += Self.barWidth + Self.barGap
        }
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateAnimation()
    }

    func setPlaying(_ playing: Bool) {
        guard isPlaying != playing else { return }
        isPlaying = playing
        isHidden = !playing
        updateAnimation()
    }

    private func updateAnimation() {
        bars.forEach { $0.removeAnimation(forKey: "wave") }
        guard isPlaying, window != nil else { return }
        let now = CACurrentMediaTime()
        bars.enumerated().forEach { index, bar in
            let animation = CABasicAnimation(keyPath: "transform.scale.y")
            animation.fromValue = 0.3
            animation.toValue = 1
            animation.duration = 0.38
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.beginTime = now + 0.12 * Double(index)
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.fillMode = .backwards
            bar.add(animation, forKey: "wave")
        }
    }
}

// MARK: - Preset card / saved cell / talk button / scrim

final class FormantPresetCard: UIControl {
    static let size = CGSize(width: 68, height: 86)
    let preset: FormantPreset
    var onTap: (() -> Void)?
    private let border = UIView()
    private let cover = UIImageView()
    private var coverPoint = CGPoint.zero
    private let usingBadge = LiveText(.caption, tone: .primary, alignment: .center, emphasized: true)

    init(preset: FormantPreset) {
        self.preset = preset
        super.init(frame: .zero)
        layer.cornerRadius = 16
        clipsToBounds = true
        backgroundColor = UIColor(hex: 0x2A2536)

        cover.contentMode = .scaleAspectFill
        cover.isUserInteractionEnabled = false
        if preset.hasPortrait {
            cover.image = VoiceChangerArt.portrait(
                named: preset.coverName, gradient: preset.gradient, size: CGSize(width: 84, height: 108))
        } else {
            cover.image = VoiceChangerArt.fingerprint(pitch: 0, thickness: 0, size: 108)
        }
        addSubview(cover)
        cover.snp.makeConstraints { make in make.edges.equalToSuperview() }

        let scrim = GradientScrim()
        scrim.isUserInteractionEnabled = false
        addSubview(scrim)
        scrim.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalToSuperview().multipliedBy(0.55)
        }

        let name = LiveText(.caption, tone: .primary, alignment: .center, emphasized: true)
        name.text = preset.name
        name.isUserInteractionEnabled = false
        addSubview(name)
        name.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(4)
            make.bottom.equalToSuperview().inset(7)
        }

        border.isUserInteractionEnabled = false
        border.layer.cornerRadius = 16
        border.layer.borderWidth = 2
        border.layer.borderColor = UIColor.clear.cgColor
        addSubview(border)
        border.snp.makeConstraints { make in make.edges.equalToSuperview() }

        usingBadge.text = LiveKitResources.localizedString("tuilivekit.voiceroom.voice.in_use")
        usingBadge.backgroundColor = UIColor(hex: 0x3DDC84)
        usingBadge.textColor = UIColor(hex: 0x102B1D)
        usingBadge.layer.cornerRadius = 8
        usingBadge.clipsToBounds = true
        usingBadge.isUserInteractionEnabled = false
        usingBadge.isHidden = true
        addSubview(usingBadge)
        usingBadge.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(5)
            make.centerX.equalToSuperview()
            make.width.equalToSuperview().inset(6)
            make.height.equalTo(16)
        }
        snp.makeConstraints { make in make.size.equalTo(Self.size) }
        addTarget(self, action: #selector(tap), for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSelected(_ selected: Bool) { border.layer.borderColor = (selected ? UIColor.white : .clear).cgColor }

    func setUsing(_ using: Bool) { usingBadge.isHidden = !using }

    func updateCustomCover(_ point: CGPoint) {
        guard point != coverPoint else { return }
        coverPoint = point
        cover.image = VoiceChangerArt.fingerprint(pitch: point.x, thickness: point.y, size: 108)
    }

    @objc private func tap() { onTap?() }
}

final class SavedVoiceCell: UIControl {
    var onTap: (() -> Void)?
    var onDelete: (() -> Void)?

    init(voice: SavedVoice, managing: Bool) {
        super.init(frame: .zero)
        let cover = UIImageView()
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 14
        cover.image = VoiceChangerArt.fingerprint(pitch: voice.pitch, thickness: voice.thickness, size: 100)
        cover.isUserInteractionEnabled = false
        addSubview(cover)
        let name = LiveText(.caption, tone: .primary, alignment: .center)
        name.text = voice.name
        name.isUserInteractionEnabled = false
        addSubview(name)
        cover.snp.makeConstraints { make in
            make.top.centerX.equalToSuperview()
            make.size.equalTo(96)
        }
        name.snp.makeConstraints { make in
            make.top.equalTo(cover.snp.bottom).offset(6)
            make.leading.trailing.equalToSuperview()
        }
        snp.makeConstraints { make in make.width.equalTo(96) }

        if managing {
            let delete = UIButton(type: .system)
            delete.setTitle("✕", for: .normal)
            delete.setTitleColor(.white, for: .normal)
            delete.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
            delete.backgroundColor = VoiceLoungeColor.rose
            delete.layer.cornerRadius = 11
            delete.addTarget(self, action: #selector(tapDelete), for: .touchUpInside)
            addSubview(delete)
            delete.snp.makeConstraints { make in
                make.top.trailing.equalTo(cover).inset(UIEdgeInsets(top: -6, left: 0, bottom: 0, right: -6))
                make.size.equalTo(22)
            }
        }
        addTarget(self, action: #selector(tap), for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func tap() { onTap?() }
    @objc private func tapDelete() { onDelete?() }
}

/// 「捏一个 · 去基础变声」虚线加卡（对标 Android newCell）。
final class VoiceAddCell: UIControl {
    var onTap: (() -> Void)?
    private let dashed = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        dashed.strokeColor = UIColor.white.withAlphaComponent(0.3).cgColor
        dashed.fillColor = UIColor.clear.cgColor
        dashed.lineDashPattern = [5, 4]
        dashed.lineWidth = 1.5
        layer.addSublayer(dashed)

        let plus = LiveText(.pageTitle, tone: .secondary, alignment: .center)
        plus.text = "+"
        plus.isUserInteractionEnabled = false
        addSubview(plus)
        let title = LiveText(.caption, tone: .secondary, alignment: .center)
        title.text = "捏一个"
        title.isUserInteractionEnabled = false
        addSubview(title)
        let sub = LiveText(.metadata, tone: .tertiary, alignment: .center)
        sub.text = "去基础变声"
        sub.isUserInteractionEnabled = false
        addSubview(sub)

        plus.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalToSuperview().offset(24)
        }
        title.snp.makeConstraints { make in
            make.top.equalTo(plus.snp.bottom).offset(6)
            make.leading.trailing.equalToSuperview()
        }
        sub.snp.makeConstraints { make in
            make.top.equalTo(title.snp.bottom).offset(2)
            make.leading.trailing.equalToSuperview()
        }
        snp.makeConstraints { make in make.width.equalTo(96) }
        addTarget(self, action: #selector(tap), for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        dashed.frame = bounds
        dashed.path =
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: bounds.width, height: 96), cornerRadius: 14).cgPath
    }

    @objc private func tap() { onTap?() }
}

private enum VoiceActionAppearance {
    static let height: CGFloat = 52
    static let micWidthRatio: CGFloat = 0.66
    static var font: UIFont { VoiceLoungeFont.scaled(.systemFont(ofSize: 16, weight: .semibold)) }
    static let restoreIcon = LiveKitResources.image(named: "livekit_voicelounge_voice_restore")?.withRenderingMode(
        .alwaysTemplate)

    static func setRestoreStyle(_ restoring: Bool, on button: UIButton, fill: UIColor) {
        button.tintColor = .white
        button.setImage(restoring ? restoreIcon : nil, for: .normal)
        button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        button.titleEdgeInsets = restoring ? UIEdgeInsets(top: 0, left: 3, bottom: 0, right: -3) : .zero
        button.imageEdgeInsets = restoring ? UIEdgeInsets(top: 0, left: -3, bottom: 0, right: 3) : .zero
        button.backgroundColor = restoring ? UIColor.white.withAlphaComponent(0.10) : fill
        button.layer.borderWidth = restoring ? 1.5 : 0
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.58).cgColor
    }
}

/// 切页、取消跟踪与松手不同：前两者不会触发回放。
final class VoiceTalkButton: UIControl {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    var onCancel: (() -> Void)?
    private var pressed = false
    private let idleTitle: String
    private let idleBackground: UIColor
    private let idleForeground: UIColor
    private let label = LiveText(.metadata, tone: .secondary, alignment: .center)
    private let icon = UIImageView()

    init() {
        idleTitle = LiveKitResources.localizedString("tuilivekit.voiceroom.voice.hold_to_preview")
        idleBackground = UIColor(hex: 0x383440)
        idleForeground = .white
        super.init(frame: .zero)
        backgroundColor = idleBackground
        layer.cornerRadius = VoiceActionAppearance.height / 2
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = idleTitle
        label.text = idleTitle
        label.isUserInteractionEnabled = false
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.isUserInteractionEnabled = false
        icon.image = LiveKitResources.image(named: "livekit_voicelounge_bar_mic")?.withRenderingMode(.alwaysTemplate)
        label.textColor = idleForeground
        label.font = VoiceActionAppearance.font
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.alignment = .center
        row.spacing = 6
        row.isUserInteractionEnabled = false
        addSubview(row)
        icon.snp.makeConstraints { $0.size.equalTo(20) }
        row.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview().offset(6)
            make.trailing.lessThanOrEqualToSuperview().inset(6)
        }
        addTarget(self, action: #selector(down), for: .touchDown)
        addTarget(self, action: #selector(up), for: [.touchUpInside, .touchUpOutside])
        addTarget(self, action: #selector(reset), for: .touchCancel)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc func reset() { finish(cancelled: true) }

    @objc private func down() {
        guard !pressed else { return }
        pressed = true
        backgroundColor = .white
        let ink = UIColor(red: 0.1, green: 0.09, blue: 0.15, alpha: 1)
        icon.tintColor = ink
        label.textColor = ink
        label.text = LiveKitResources.localizedString("tuilivekit.voiceroom.voice.release_to_preview")
        onPress?()
    }

    @objc private func up() { finish(cancelled: false) }

    private func finish(cancelled: Bool) {
        guard pressed else { return }
        pressed = false
        backgroundColor = idleBackground
        icon.tintColor = .white
        label.textColor = idleForeground
        label.text = idleTitle
        if cancelled { onCancel?() } else { onRelease?() }
    }
}

/// 底部透明 → 黑的渐变暗角，用于立绘卡的文字衬底。
final class GradientScrim: UIView {
    private let gradient = CAGradientLayer()
    override init(frame: CGRect) {
        super.init(frame: frame)
        gradient.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.78).cgColor]
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
        layer.addSublayer(gradient)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews();
        gradient.frame = bounds
    }
}

// MARK: - Helpers

private extension UIButton { func setTitleColor(_ color: UIColor) { setTitleColor(color, for: .normal) } }

private extension String {
    static var voiceOriginal: String { LiveKitResources.localizedString("tuilivekit.voiceroom.voice.original") }
}

private extension UIColor {
    convenience init(hex: Int) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// 按 RGB 等比压暗，与 Android `darken(c, factor)` 同算法。
    func darkened(_ factor: CGFloat) -> UIColor {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return UIColor(red: red * factor, green: green * factor, blue: blue * factor, alpha: alpha)
    }
}

func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let keyWindow = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
    var top = keyWindow?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
}
