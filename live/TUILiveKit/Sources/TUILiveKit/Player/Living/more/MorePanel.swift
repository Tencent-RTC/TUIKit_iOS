import AtomicXCore
import SnapKit
import UIKit

@MainActor final class MorePanel: BottomSheetView {
    var onFloatingWindowRequested: (() -> Void)?

    override var sheetHeight: CGFloat { 135 + (window?.safeAreaInsets.bottom ?? 0) }

    private var generation = 0
    private var actionPending = false
    private let qualityItem: MoreItemView
    private let floatingItem: MoreItemView
    private let qualityPanel = QualityPanel(frame: .zero)

    override init(frame: CGRect) {
        qualityItem = MoreItemView(
            icon: makeMoreQualityIcon(), title: LiveKitResources.localizedString("tuilivekit.player.more.auto"),
            accessibilityLabel: LiveKitResources.localizedString("tuilivekit.player.more.quality"))
        floatingItem = MoreItemView(
            icon: LiveKitResources.image(named: "livekit_float_window")?.withRenderingMode(.alwaysOriginal),
            title: LiveKitResources.localizedString("tuilivekit.player.floating_play"))
        super.init(frame: frame)
        qualityPanel.onSwitched = { [weak self] in
            guard let self, let name = self.qualityPanel.currentDisplayName else { return }
            self.qualityItem.setTitle(name)
        }
        configureUI()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        updateSheetHeight(animated: false)
    }

    func configure(player: AtomicPlayer?, liveID: String?) { qualityPanel.configure(player: player, liveID: liveID) }

    func show() {
        generation += 1
        actionPending = false
        qualityPanel.refresh()
        qualityItem.isHidden = !qualityPanel.hasMultipleQualities
        if let name = qualityPanel.currentDisplayName { qualityItem.setTitle(name) }
        present()
    }

    func dismissAll() {
        generation += 1
        actionPending = false
        qualityPanel.dismiss()
        dismiss()
    }

    private func configureUI() {
        let row = UIStackView(arrangedSubviews: [qualityItem, floatingItem, UIView(), UIView(), UIView()])
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.alignment = .fill
        row.spacing = 0
        contentView.addSubview(row)
        row.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(16)
            make.top.equalToSuperview().offset(37)
            make.height.equalTo(76)
        }

        qualityItem.addAction(UIAction { [weak self] _ in self?.openQualityPanel() }, for: .touchUpInside)
        floatingItem.addAction(UIAction { [weak self] _ in self?.requestFloatingWindow() }, for: .touchUpInside)
    }

    private func openQualityPanel() {
        guard qualityPanel.hasMultipleQualities, let window else { return }
        if qualityPanel.superview !== window {
            window.addSubview(qualityPanel)
            qualityPanel.snp.remakeConstraints { make in make.edges.equalToSuperview() }
        }
        dismissWithCompletion { [weak self] _ in self?.qualityPanel.present() }
    }

    private func requestFloatingWindow() {
        guard !actionPending else { return }
        actionPending = true
        let request = generation
        dismissWithCompletion { [weak self] finished in
            guard let self else { return }
            guard finished, self.generation == request else {
                self.actionPending = false
                return
            }
            self.actionPending = false
            self.onFloatingWindowRequested?()
        }
    }
}

@MainActor private final class MoreItemView: UIControl {
    override var isHighlighted: Bool {
        didSet { UIView.animate(withDuration: 0.2) { self.alpha = self.isHighlighted ? 0.65 : 1 } }
    }

    private let titleLabel = UILabel()

    init(icon: UIImage?, title: String, accessibilityLabel: String? = nil) {
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = true
        isAccessibilityElement = true
        self.accessibilityLabel = accessibilityLabel ?? title
        accessibilityTraits = .button

        let iconPlate = UIView()
        iconPlate.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        iconPlate.layer.cornerRadius = 22
        iconPlate.clipsToBounds = true
        iconPlate.isUserInteractionEnabled = false
        addSubview(iconPlate)

        let iconView = UIImageView(image: icon)
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        iconPlate.addSubview(iconView)

        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 11, weight: .light)
        titleLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        iconPlate.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(4)
            make.centerX.equalToSuperview()
            make.width.height.equalTo(44)
        }
        iconView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.height.equalTo(22)
        }
        titleLabel.snp.makeConstraints { make in
            make.top.equalTo(iconPlate.snp.bottom).offset(8)
            make.leading.trailing.equalToSuperview().inset(4)
            make.height.equalTo(16)
            make.bottom.equalToSuperview().inset(4)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setTitle(_ title: String) { titleLabel.text = title }
}

private func makeMoreQualityIcon() -> UIImage? {
    let size = CGSize(width: 22, height: 22)
    return UIGraphicsImageRenderer(size: size).image { rendererContext in
        let context = rendererContext.cgContext
        context.scaleBy(x: size.width / 24, y: size.height / 24)
        UIColor.white.withAlphaComponent(0.9).setStroke()

        let path = UIBezierPath()
        path.lineWidth = 1.6
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.append(UIBezierPath(roundedRect: CGRect(x: 2.5, y: 4.5, width: 19, height: 13), cornerRadius: 2))
        path.move(to: CGPoint(x: 8, y: 21))
        path.addLine(to: CGPoint(x: 16, y: 21))
        path.move(to: CGPoint(x: 12, y: 17.5))
        path.addLine(to: CGPoint(x: 12, y: 21))
        path.move(to: CGPoint(x: 8, y: 9))
        path.addLine(to: CGPoint(x: 8, y: 13))
        path.move(to: CGPoint(x: 11, y: 9))
        path.addLine(to: CGPoint(x: 11, y: 13))
        path.move(to: CGPoint(x: 8, y: 11))
        path.addLine(to: CGPoint(x: 11, y: 11))
        path.move(to: CGPoint(x: 14, y: 9))
        path.addLine(to: CGPoint(x: 15.5, y: 9))
        path.addCurve(
            to: CGPoint(x: 15.5, y: 13), controlPoint1: CGPoint(x: 17.6, y: 9), controlPoint2: CGPoint(x: 17.6, y: 13))
        path.addLine(to: CGPoint(x: 14, y: 13))
        path.close()
        path.stroke()
    }.withRenderingMode(.alwaysOriginal)
}
