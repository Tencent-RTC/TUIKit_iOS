import AtomicXCore
import SnapKit
import UIKit

@MainActor final class QualityPanel: BottomSheetView {
    var landscape = false

    private var player: AtomicPlayer?
    private var liveID: String?
    private var qualities: [String] = []
    private var currentQuality: String?
    private let stack = UIStackView()
    private let landscapeTitle = UILabel()

    override var sheetHeight: CGFloat {
        landscape
            ? 0
            : Style.listTop + CGFloat(qualities.count) * (Style.rowHeight + Style.rowGap) + Style.bottomPadding
                + safeAreaInsets.bottom
    }

    override var dimsBackground: Bool { !landscape }

    override init(frame: CGRect) {
        super.init(frame: frame)
        sheetTitle = LiveKitResources.localizedString("tuilivekit.player.more.quality")
        stack.axis = .vertical
        stack.spacing = Style.rowGap
        contentView.addSubview(stack)
        stack.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Style.listTop)
            make.leading.trailing.equalToSuperview().inset(Style.horizontalInset)
        }
        landscapeTitle.text = LiveKitResources.localizedString("tuilivekit.player.more.quality")
        landscapeTitle.font = .systemFont(ofSize: 14, weight: .medium)
        landscapeTitle.textColor = .white
    }

    override func sheetWillPresent() {
        guard landscape else { return }
        sheetTitle = nil
        contentView.snp.remakeConstraints { make in
            make.top.bottom.trailing.equalToSuperview()
            make.width.equalTo(250)
        }
        stack.snp.remakeConstraints { make in
            make.top.equalToSuperview().offset(60)
            make.leading.trailing.equalToSuperview().inset(18)
        }
        guard landscapeTitle.superview == nil else { return }
        contentView.addSubview(landscapeTitle)
        landscapeTitle.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(30)
            make.top.equalToSuperview().offset(22)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(player: AtomicPlayer?, liveID: String?) {
        self.player = player
        self.liveID = liveID
    }

    func refresh() {
        guard let player else {
            qualities = []
            currentQuality = nil
            rebuildRows()
            return
        }
        qualities = Self.fetchQualities(player: player)
        currentQuality = QualitySelection.resolve(player: player, liveID: liveID, qualities: qualities)
        rebuildRows()
    }

    private func rebuildRows() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        qualities.forEach { quality in
            let row = QualityRow(title: QualityFormatter.displayName(quality), isSelected: quality == currentQuality) {
                [weak self] in
                guard let self else { return }
                self.dismissWithCompletion { _ in self.handleSelect(quality) }
            }
            row.snp.makeConstraints { make in make.height.equalTo(Style.rowHeight) }
            stack.addArrangedSubview(row)
        }
    }

    private func handleSelect(_ quality: String) {
        QualitySelection.select(player: player, liveID: liveID, quality: quality)
        currentQuality = quality
        if let player, let liveID { Self.switchStream(player: player, liveID: liveID, quality: quality) }
    }

    private static func fetchQualities(player: AtomicPlayer) -> [String] {
        parseStreamQualities(player.getStreamList())
    }

    private static func parseStreamQualities(_ streams: [VideoStream]) -> [String] {
        let qualities = streams.compactMap { $0.quality.isEmpty ? nil : $0.quality }
        var seen = Set<String>()
        return qualities.filter { seen.insert($0).inserted }.sorted {
            (Int($0.filter(\.isNumber)) ?? 0) > (Int($1.filter(\.isNumber)) ?? 0)
        }
    }

    private static func switchStream(player: AtomicPlayer, liveID: String, quality: String) {
        guard !liveID.isEmpty else { return }
        LiveKitLog.info("[QualityPanel] switchStream liveID=\(liveID) quality=\(quality)")
        player.switchStream(url: "livekit://liveid=\(liveID)?quality=\(quality)") { result in
            if case let .failure(error) = result {
                LiveKitLog.error("[QualityPanel] switchStream failed quality=\(quality) error=\(error)")
            }
        }
    }

    private enum Style {
        static let listTop: CGFloat = 64
        static let rowHeight: CGFloat = 48
        static let rowGap: CGFloat = 10
        static let bottomPadding: CGFloat = 16
        static let horizontalInset: CGFloat = 16
    }
}

private final class QualityRow: UIControl {
    private let gradientLayer = CAGradientLayer()
    private let onTap: () -> Void

    init(title: String, isSelected: Bool, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        layer.cornerRadius = Style.cornerRadius
        layer.borderWidth = isSelected ? Style.selectedBorderWidth : Style.idleBorderWidth
        layer.borderColor = (isSelected ? LiveTheme.Color.brandBlue : PusherSettingsSelectionStyle.idleBorder).cgColor
        backgroundColor = isSelected ? .clear : PusherSettingsSelectionStyle.idleBackground

        if isSelected {
            gradientLayer.colors = [
                PusherSettingsSelectionStyle.selectedTop.cgColor, PusherSettingsSelectionStyle.selectedBottom.cgColor,
            ]
            gradientLayer.startPoint = CGPoint(x: 0.5, y: 0)
            gradientLayer.endPoint = CGPoint(x: 0.5, y: 1)
            gradientLayer.cornerRadius = Style.cornerRadius
            layer.insertSublayer(gradientLayer, at: 0)
        }

        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 16, weight: isSelected ? .semibold : .regular)
        label.textColor = isSelected ? Style.selectedText : Style.normalText
        label.isUserInteractionEnabled = false
        addSubview(label)
        label.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Style.horizontalInset)
            make.trailing.lessThanOrEqualToSuperview().offset(-Style.horizontalInset)
            make.centerY.equalToSuperview()
        }

        addAction(UIAction { [weak self] _ in self?.onTap() }, for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradientLayer.frame = bounds
    }

    private enum Style {
        static let cornerRadius: CGFloat = 12
        static let selectedBorderWidth: CGFloat = 1.5
        static let idleBorderWidth: CGFloat = 1
        static let horizontalInset: CGFloat = 16
        static let selectedText = UIColor.white
        static let normalText = UIColor.white.withAlphaComponent(0.75)
    }
}

@MainActor private enum QualitySelection {
    static var activeKey: String?
    static var currentQuality: String?

    static func key(player: AtomicPlayer?, liveID: String?) -> String {
        guard let player else { return liveID ?? "" }
        return "\(ObjectIdentifier(player).hashValue):\(liveID ?? "")"
    }

    static func resolve(player: AtomicPlayer?, liveID: String?, qualities: [String]) -> String? {
        let key = key(player: player, liveID: liveID)
        if activeKey != key {
            activeKey = key
            currentQuality = nil
        }
        if let current = currentQuality, qualities.contains(current) { return current }
        currentQuality = qualities.first
        return currentQuality
    }

    static func select(player: AtomicPlayer?, liveID: String?, quality: String) {
        activeKey = key(player: player, liveID: liveID)
        currentQuality = quality
    }
}

enum QualityFormatter {
    static func displayName(_ quality: String) -> String {
        let value = Int(quality.filter(\.isNumber)) ?? 0
        let key: String
        switch value {
        case 1080...: key = "tuilivekit.player.more.quality_fhd"
        case 720...: key = "tuilivekit.player.more.quality_hd"
        default: key = "tuilivekit.player.more.quality_sd"
        }
        return LiveKitResources.localizedString(key)
    }
}
