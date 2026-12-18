import Foundation
import UIKit
import SnapKit
import Kingfisher

final class AvatarPickerSheetController: UIViewController {
    /// 「默认头像」选项：网格第一格显示按 fallbackName 生成的文字头像（与调用方兜底头像一致），
    /// 选中时回调 onSelected，调用方据此清空自定义头像。
    struct DefaultAvatarOption {
        let fallbackName: String
        let onSelected: () -> Void
    }

    private static let panelHeightRatio: CGFloat = 0.6

    private static let panelCornerRadius: CGFloat = MetricsScheme.sheetRadius

    private static let headerHorizontalPadding: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    private static let headerVerticalPadding: CGFloat = 14


    private static let closeButtonSize: CGFloat = 32

    private static let closeSymbolFontSize: CGFloat = 18

    private static let gridPadding: CGFloat = CGFloat(SpacingScheme.iconIconSpacing)

    fileprivate static let cellAvatarSize: CGFloat = 64

    private static let cellAvatarPadding: CGFloat = CGFloat(SpacingScheme.smallSpacing)



    private let imageUrlList: [String]

    private let columnCount: Int

    private let onImageSelected: (String) -> Void

    private let defaultOption: DefaultAvatarOption?

    private let selectedImageUrl: String?

    /// 仅在调用方传入默认项或当前选中 url 时显示选中态，其它调用处保持原样
    private var showsSelection: Bool {
        defaultOption != nil || !(selectedImageUrl ?? "").isEmpty
    }

    private var defaultItemOffset: Int {
        defaultOption == nil ? 0 : 1
    }

    private let dimView = UIControl()

    private let panelView = UIView()

    private let titleLabel = UILabel()

    private let closeButton: ExpandedHitButton = {
        let button = ExpandedHitButton(type: .custom)
        button.hitAreaExpansion = 6
        return button
    }()

    private var collectionView: UICollectionView?

    init(
        title: String,
        imageUrlList: [String],
        columnCount: Int = 4,
        selectedImageUrl: String? = nil,
        defaultOption: DefaultAvatarOption? = nil,
        onImageSelected: @escaping (String) -> Void
    ) {
        self.imageUrlList = imageUrlList
        self.columnCount = max(1, columnCount)
        self.selectedImageUrl = selectedImageUrl
        self.defaultOption = defaultOption
        self.onImageSelected = onImageSelected
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        titleLabel.text = title
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        constructViewHierarchy()
        activateConstraints()
        bindInteraction()
        setupViewStyle()
    }

    private func constructViewHierarchy() {
        view.addSubview(dimView)
        view.addSubview(panelView)
        panelView.addSubview(titleLabel)
        panelView.addSubview(closeButton)
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        layout.sectionInset = UIEdgeInsets(
            top: 0,
            left: Self.gridPadding,
            bottom: Self.gridPadding,
            right: Self.gridPadding
        )
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.register(AvatarPickerSheetCell.self, forCellWithReuseIdentifier: AvatarPickerSheetCell.reuseIdentifier)
        collectionView.dataSource = self
        collectionView.delegate = self
        self.collectionView = collectionView
        panelView.addSubview(collectionView)
    }

    private func activateConstraints() {
        dimView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        panelView.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalTo(UIScreen.main.bounds.height * Self.panelHeightRatio)
        }
        titleLabel.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalToSuperview().offset(Self.headerVerticalPadding)
        }
        closeButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.headerHorizontalPadding)
            make.centerY.equalTo(titleLabel)
            make.width.height.equalTo(Self.closeButtonSize)
        }
        collectionView?.snp.makeConstraints { make in
            make.top.equalTo(titleLabel.snp.bottom).offset(Self.headerVerticalPadding)
            make.leading.trailing.bottom.equalToSuperview()
        }
    }

    private func bindInteraction() {
        dimView.addTarget(self, action: #selector(handleDismiss), for: .touchUpInside)
        closeButton.addTarget(self, action: #selector(handleDismiss), for: .touchUpInside)
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        view.backgroundColor = .clear
        dimView.backgroundColor = TUIChatKitTheme.colors.bgColorMask
        panelView.backgroundColor = colors.listColorDefault
        panelView.layer.cornerRadius = Self.panelCornerRadius
        panelView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        panelView.layer.masksToBounds = true

        titleLabel.font = FontScheme.fontNavTitle
        titleLabel.textColor = colors.textColorPrimary

        closeButton.setTitle("✕", for: .normal)
        closeButton.setTitleColor(colors.textColorSecondary, for: .normal)
        closeButton.titleLabel?.font = UIFont.systemFont(ofSize: Self.closeSymbolFontSize)

        collectionView?.backgroundColor = colors.listColorDefault
    }

    @objc private func handleDismiss() {
        dismiss(animated: true)
    }
}

extension AvatarPickerSheetController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return imageUrlList.count + defaultItemOffset
    }

    func collectionView(
        _ collectionView: UICollectionView,
        cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: AvatarPickerSheetCell.reuseIdentifier,
            for: indexPath
        ) as? AvatarPickerSheetCell else {
            return UICollectionViewCell()
        }
        let selectedUrl = selectedImageUrl ?? ""
        if let defaultOption = defaultOption, indexPath.item == 0 {
            cell.configureDefault(fallbackName: defaultOption.fallbackName)
            cell.setSelectionIndicatorVisible(selectedUrl.isEmpty)
        } else {
            let imageUrl = imageUrlList[indexPath.item - defaultItemOffset]
            cell.configure(imageUrl: imageUrl)
            cell.setSelectionIndicatorVisible(showsSelection && !selectedUrl.isEmpty && imageUrl == selectedUrl)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if let defaultOption = defaultOption, indexPath.item == 0 {
            dismiss(animated: true) {
                defaultOption.onSelected()
            }
            return
        }
        let imageUrl = imageUrlList[indexPath.item - defaultItemOffset]
        dismiss(animated: true) { [onImageSelected] in
            onImageSelected(imageUrl)
        }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let totalPadding = Self.gridPadding * 2
        let itemWidth = floor((collectionView.bounds.width - totalPadding) / CGFloat(columnCount))
        let itemHeight = Self.cellAvatarSize + Self.cellAvatarPadding * 2
        return CGSize(width: itemWidth, height: itemHeight)
    }
}

private final class AvatarPickerSheetCell: UICollectionViewCell {
    static let reuseIdentifier = "AvatarPickerSheetCell"

    private static let selectionRingPadding: CGFloat = 3

    private static let selectionRingWidth: CGFloat = 2

    private static let defaultAvatarFontSize: CGFloat = 23

    private let avatarImageView = UIImageView()

    private let defaultAvatarView = ChatAvatarView(
        cornerRadius: MetricsScheme.avatarRadius,
        fontSize: AvatarPickerSheetCell.defaultAvatarFontSize
    )

    private let selectionRingView = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.addSubview(selectionRingView)
        contentView.addSubview(avatarImageView)
        contentView.addSubview(defaultAvatarView)
        avatarImageView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.height.equalTo(AvatarPickerSheetController.cellAvatarSize)
        }
        defaultAvatarView.snp.makeConstraints { make in
            make.edges.equalTo(avatarImageView)
        }
        selectionRingView.snp.makeConstraints { make in
            make.edges.equalTo(avatarImageView).inset(-Self.selectionRingPadding)
        }
        defaultAvatarView.isUserInteractionEnabled = false
        defaultAvatarView.isHidden = true
        selectionRingView.isUserInteractionEnabled = false
        selectionRingView.isHidden = true
        selectionRingView.backgroundColor = .clear
        selectionRingView.layer.borderWidth = Self.selectionRingWidth
        selectionRingView.layer.cornerRadius = MetricsScheme.avatarRadius + Self.selectionRingPadding
        avatarImageView.contentMode = .scaleAspectFill
        avatarImageView.layer.cornerRadius = MetricsScheme.avatarRadius
        avatarImageView.layer.masksToBounds = true
        avatarImageView.backgroundColor = TUIChatKitTheme.colors.bgColorAvatar
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatarImageView.kf.cancelDownloadTask()
        avatarImageView.image = nil
        defaultAvatarView.isHidden = true
        selectionRingView.isHidden = true
    }

    func configure(imageUrl: String) {
        avatarImageView.isHidden = false
        defaultAvatarView.isHidden = true
        avatarImageView.kf.setImage(with: URL(string: imageUrl))
    }

    func configureDefault(fallbackName: String) {
        avatarImageView.kf.cancelDownloadTask()
        avatarImageView.image = nil
        avatarImageView.isHidden = true
        defaultAvatarView.isHidden = false
        defaultAvatarView.configure(avatarURL: nil, fallbackName: fallbackName)
    }

    func setSelectionIndicatorVisible(_ visible: Bool) {
        selectionRingView.isHidden = !visible
        selectionRingView.layer.borderColor = TUIChatKitTheme.colors.buttonColorPrimaryDefault.cgColor
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        selectionRingView.layer.borderColor = TUIChatKitTheme.colors.buttonColorPrimaryDefault.cgColor
    }
}