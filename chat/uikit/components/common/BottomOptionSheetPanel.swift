import UIKit
import SnapKit

public final class BottomOptionSheetPanel: UIViewController {
    public struct Option {
        public let title: String
        public let isDangerous: Bool

        public init(title: String, isDangerous: Bool = false) {
            self.title = title
            self.isDangerous = isDangerous
        }
    }

    private static let panelCornerRadius: CGFloat = MetricsScheme.sheetRadius

    private static let rowHeight: CGFloat = MetricsScheme.settingCellH

    private static let groupSpacing: CGFloat = MetricsScheme.groupGap

    private static let separatorHeight: CGFloat = MetricsScheme.hairline

    private static let animationDuration: TimeInterval = 0.25

    private static let maxPanelRatio: CGFloat = 0.75

    private static let headerVerticalPadding: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    private static let headerHorizontalPadding: CGFloat = CGFloat(SpacingScheme.normalSpacing)

    private let options: [Option]

    private let headerMessage: String?

    private let headerLabel = UILabel()

    private let headerContainer = UIView()

    private let headerSeparator = UIView()

    private let onSelect: (Int) -> Void

    private let dimView = UIControl()

    private let contentView = UIView()

    private let optionsGroupView = UIView()

    private let optionsScrollView = UIScrollView()

    private let optionsContentView = UIView()

    private let cancelButton = UIButton(type: .custom)

    private let bottomFillView = UIView()

    public init(options: [Option], headerMessage: String? = nil, onSelect: @escaping (Int) -> Void) {
        self.options = options
        self.headerMessage = headerMessage
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        setupViews()
        activateConstraints()
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applyMaxHeightLimit()
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        playPresentAnimationIfNeeded()
    }

    private func setupViews() {
        let colors = TUIChatKitTheme.colors
        view.backgroundColor = .clear
        dimView.backgroundColor = colors.bgColorMask
        dimView.alpha = 0
        dimView.addTarget(self, action: #selector(handleDismiss), for: .touchUpInside)

        contentView.backgroundColor = colors.bgColorBottomBar
        contentView.layer.cornerRadius = Self.panelCornerRadius
        contentView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        contentView.clipsToBounds = true
        optionsGroupView.backgroundColor = colors.bgColorDialog
        bottomFillView.backgroundColor = colors.bgColorDialog
        optionsScrollView.showsVerticalScrollIndicator = true
        optionsScrollView.alwaysBounceVertical = false
        optionsScrollView.contentInsetAdjustmentBehavior = .never

        cancelButton.backgroundColor = colors.bgColorDialog
        cancelButton.setTitle(LocalizedChatString("Cancel"), for: .normal)
        cancelButton.setTitleColor(colors.textColorPrimary, for: .normal)
        cancelButton.titleLabel?.font = FontScheme.fontBody
        cancelButton.addTarget(self, action: #selector(handleDismiss), for: .touchUpInside)

        view.addSubview(dimView)
        view.addSubview(contentView)
        contentView.addSubview(optionsGroupView)
        if let headerMessage, !headerMessage.isEmpty {
            headerLabel.text = headerMessage
            headerLabel.font = FontScheme.fontSummary
            headerLabel.textColor = colors.textColorSecondary
            headerLabel.textAlignment = .center
            headerLabel.numberOfLines = 0
            headerContainer.backgroundColor = colors.bgColorDialog
            headerSeparator.backgroundColor = colors.strokeColorPrimary
            contentView.addSubview(headerContainer)
            headerContainer.addSubview(headerLabel)
            headerContainer.addSubview(headerSeparator)
        }
        optionsGroupView.addSubview(optionsScrollView)
        optionsScrollView.addSubview(optionsContentView)
        contentView.addSubview(cancelButton)
        contentView.addSubview(bottomFillView)
        buildOptionRows()
    }

    private func buildOptionRows() {
        let colors = TUIChatKitTheme.colors
        var previousRow: UIView?
        for (index, option) in options.enumerated() {
            let row = UIButton(type: .custom)
            row.tag = index
            row.setTitle(option.title, for: .normal)
            row.setTitleColor(option.isDangerous ? colors.textColorError : colors.textColorPrimary, for: .normal)
            row.titleLabel?.font = FontScheme.fontBody
            row.addTarget(self, action: #selector(handleOptionTapped(_:)), for: .touchUpInside)
            optionsContentView.addSubview(row)
            row.snp.makeConstraints { make in
                make.leading.trailing.equalToSuperview()
                make.height.equalTo(Self.rowHeight)
                if let previousRow = previousRow {
                    make.top.equalTo(previousRow.snp.bottom)
                } else {
                    make.top.equalToSuperview()
                }
            }
            if index > 0 {
                let separator = UIView()
                separator.backgroundColor = colors.strokeColorPrimary
                optionsContentView.addSubview(separator)
                separator.snp.makeConstraints { make in
                    make.leading.trailing.equalToSuperview()
                    make.top.equalTo(row.snp.top)
                    make.height.equalTo(Self.separatorHeight)
                }
            }
            previousRow = row
        }
        if let lastRow = previousRow {
            optionsContentView.snp.makeConstraints { make in
                make.bottom.equalTo(lastRow.snp.bottom)
            }
        }
    }

    private func activateConstraints() {
        dimView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        contentView.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.greaterThanOrEqualTo(view.safeAreaLayoutGuide.snp.top)
        }
        if headerContainer.superview != nil {
            headerContainer.snp.makeConstraints { make in
                make.top.leading.trailing.equalToSuperview()
            }
            headerLabel.snp.makeConstraints { make in
                make.top.bottom.equalToSuperview().inset(Self.headerVerticalPadding)
                make.leading.trailing.equalToSuperview().inset(Self.headerHorizontalPadding)
            }
            headerSeparator.snp.makeConstraints { make in
                make.leading.trailing.bottom.equalToSuperview()
                make.height.equalTo(Self.separatorHeight)
            }
        }
        optionsGroupView.snp.makeConstraints { make in
            make.top.equalTo(optionsTopItem)
            make.leading.trailing.equalToSuperview()
        }
        optionsScrollView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        optionsContentView.snp.makeConstraints { make in
            make.edges.equalTo(optionsScrollView.contentLayoutGuide)
            make.width.equalTo(optionsScrollView.frameLayoutGuide)
        }
        cancelButton.snp.makeConstraints { make in
            make.top.equalTo(optionsGroupView.snp.bottom).offset(Self.groupSpacing)
            make.leading.trailing.equalToSuperview()
            make.bottom.equalTo(view.safeAreaLayoutGuide.snp.bottom)
            make.height.equalTo(Self.rowHeight)
        }
        bottomFillView.snp.makeConstraints { make in
            make.top.equalTo(cancelButton.snp.bottom)
            make.leading.trailing.bottom.equalToSuperview()
        }
    }

    private var optionsTopItem: ConstraintItem {
        return headerContainer.superview != nil ? headerContainer.snp.bottom : contentView.snp.top
    }

    private func applyMaxHeightLimit() {
        let headerHeight = headerContainer.superview != nil ? headerContainer.frame.height : 0
        let availableHeight = view.bounds.height
            - view.safeAreaInsets.top
            - view.safeAreaInsets.bottom
        let cancelAreaHeight = Self.rowHeight + Self.groupSpacing + headerHeight
        let maxOptionsHeight = min(
            view.bounds.height * Self.maxPanelRatio,
            availableHeight - cancelAreaHeight
        )
        guard maxOptionsHeight > 0 else { return }
        let contentHeight = CGFloat(options.count) * Self.rowHeight
        optionsGroupView.snp.remakeConstraints { make in
            make.top.equalTo(optionsTopItem)
            make.leading.trailing.equalToSuperview()
            make.height.equalTo(contentHeight).priority(.high)
            make.height.lessThanOrEqualTo(maxOptionsHeight)
        }
    }

    private func playPresentAnimationIfNeeded() {
        guard dimView.alpha == 0 else { return }
        view.layoutIfNeeded()
        contentView.transform = CGAffineTransform(translationX: 0, y: contentView.bounds.height)
        UIView.animate(withDuration: Self.animationDuration) {
            self.dimView.alpha = 1
            self.contentView.transform = .identity
        }
    }

    @objc private func handleOptionTapped(_ sender: UIButton) {
        let index = sender.tag
        guard index >= 0, index < options.count else { return }
        dismissPanel { [weak self] in
            self?.onSelect(index)
        }
    }

    @objc private func handleDismiss() {
        dismissPanel(completion: nil)
    }

    private func dismissPanel(completion: (() -> Void)?) {
        UIView.animate(withDuration: Self.animationDuration) {
            self.dimView.alpha = 0
            self.contentView.transform = CGAffineTransform(
                translationX: 0,
                y: self.contentView.bounds.height
            )
        } completion: { _ in
            self.dismiss(animated: false) {
                completion?()
            }
        }
    }
}