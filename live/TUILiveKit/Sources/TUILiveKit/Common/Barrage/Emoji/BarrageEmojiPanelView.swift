import SnapKit
import UIKit

final class BarrageEmojiPanelView: UIView {
    var onSelect: ((BarrageEmoji) -> Void)?
    var onDelete: (() -> Void)?
    var onSend: (() -> Void)?
    var isDeleteEnabled = true { didSet { deleteButton.isEnabled = isDeleteEnabled } }
    var isSendEnabled = true {
        didSet {
            sendButton.isEnabled = isSendEnabled
            sendButton.alpha = isSendEnabled ? 1 : 0.45
        }
    }

    fileprivate enum Constants {
        static let itemSize = CGSize(width: 29, height: 29)
        static let columnCount = 8
        static let gridHorizontalInset: CGFloat = 9
        static let verticalSpacing: CGFloat = 11
        static let sectionInset = UIEdgeInsets(top: 0, left: 9, bottom: 16, right: 9)
        static let titleTop: CGFloat = 8
        static let titleHeight: CGFloat = 22
        static let titleLeading: CGFloat = 16
        static let collectionTop: CGFloat = 40.5
        static let pageDownSize = CGSize(width: 32, height: 34)
        static let deleteSize = CGSize(width: 44, height: 32)
        static let sendSize = CGSize(width: 64, height: 32)
        static let controlSpacing: CGFloat = 8
        static let controlsHorizontalInset: CGFloat = 10
        static let pageDownBottomInset: CGFloat = 0
        static let controlsBottomInset: CGFloat = 1
        static let controlsReservedHeight: CGFloat = 64
    }

    private let emojis = BarrageEmoji.all
    private let collectionView: UICollectionView
    private let titleLabel = UILabel()
    private let controlsBackgroundView = UIView()
    private let controlsGradientLayer = CAGradientLayer()
    private let pageDownButton = UIButton(type: .custom)
    private let deleteButton = UIButton(type: .custom)
    private let sendButton = UIButton(type: .custom)

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.itemSize = Constants.itemSize
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = Constants.verticalSpacing
        layout.sectionInset = Constants.sectionInset
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)
        configureUI()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        collectionView.delegate = nil
        collectionView.dataSource = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        controlsGradientLayer.frame = controlsBackgroundView.bounds
    }

    private func configureUI() {
        backgroundColor = BarrageEmojiPanelStyle.background
        titleLabel.text = LiveKitResources.localizedString("tuilivekit.comment.emoji_frequently_used")
        titleLabel.font = BarrageEmojiPanelStyle.titleFont
        titleLabel.textColor = BarrageEmojiPanelStyle.titleForeground

        collectionView.backgroundColor = .clear
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.contentInset.bottom = Constants.controlsReservedHeight
        collectionView.showsVerticalScrollIndicator = false
        collectionView.register(BarrageEmojiCell.self, forCellWithReuseIdentifier: BarrageEmojiCell.reuseIdentifier)
        collectionView.dataSource = self
        collectionView.delegate = self

        controlsGradientLayer.colors = [
            BarrageEmojiPanelStyle.background.withAlphaComponent(0).cgColor, BarrageEmojiPanelStyle.background.cgColor,
            BarrageEmojiPanelStyle.background.cgColor,
        ]
        controlsGradientLayer.locations = [0, 0.2, 1]
        controlsBackgroundView.layer.addSublayer(controlsGradientLayer)

        pageDownButton.setImage(LiveKitResources.image(named: "live_barrage_collapse"), for: .normal)
        pageDownButton.imageView?.contentMode = .center
        pageDownButton.addTarget(self, action: #selector(pageDownTapped), for: .touchUpInside)

        deleteButton.setImage(LiveKitResources.image(named: "live_barrage_delete"), for: .normal)
        deleteButton.setImage(
            LiveKitResources.image(named: "live_barrage_delete")?.withTintColor(
                BarrageEmojiPanelStyle.deleteDisabledForeground, renderingMode: .alwaysOriginal), for: .disabled)
        deleteButton.imageView?.contentMode = .center
        deleteButton.backgroundColor = BarrageEmojiPanelStyle.deleteBackground
        deleteButton.layer.cornerRadius = 8
        deleteButton.addTarget(self, action: #selector(deleteTapped), for: .touchUpInside)

        sendButton.setBackgroundImage(LiveKitResources.image(named: "livekit_comment_send_background"), for: .normal)
        sendButton.layer.cornerRadius = 8
        sendButton.setTitle(LiveKitResources.localizedString("tuilivekit.common.send"), for: .normal)
        sendButton.setTitleColor(.white, for: .normal)
        sendButton.titleLabel?.font = BarrageEmojiPanelStyle.sendFont
        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)

        [titleLabel, collectionView, controlsBackgroundView, pageDownButton, deleteButton, sendButton].forEach(
            addSubview)

        titleLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Constants.titleTop)
            make.leading.equalToSuperview().offset(Constants.titleLeading)
            make.height.equalTo(Constants.titleHeight)
        }
        collectionView.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Constants.collectionTop)
            make.leading.trailing.equalToSuperview()
            make.bottom.equalTo(safeAreaLayoutGuide.snp.bottom)
        }
        controlsBackgroundView.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.equalTo(safeAreaLayoutGuide.snp.bottom).offset(-Constants.controlsReservedHeight)
        }
        pageDownButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Constants.controlsHorizontalInset)
            make.bottom.equalTo(safeAreaLayoutGuide.snp.bottom).offset(-Constants.pageDownBottomInset)
            make.size.equalTo(Constants.pageDownSize)
        }
        sendButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Constants.controlsHorizontalInset)
            make.bottom.equalTo(safeAreaLayoutGuide.snp.bottom).offset(-Constants.controlsBottomInset)
            make.size.equalTo(Constants.sendSize)
        }
        deleteButton.snp.makeConstraints { make in
            make.trailing.equalTo(sendButton.snp.leading).offset(-Constants.controlSpacing)
            make.bottom.equalTo(sendButton)
            make.size.equalTo(Constants.deleteSize)
        }
    }

    @objc private func deleteTapped() {
        guard isDeleteEnabled else { return }
        onDelete?()
    }

    @objc private func sendTapped() {
        guard isSendEnabled else { return }
        onSend?()
    }

    func resetScrollPosition() {
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.contentInset.top), animated: false)
    }

    @objc private func pageDownTapped() {
        let visibleHeight =
            collectionView.bounds.height - collectionView.contentInset.top - collectionView.contentInset.bottom
        guard visibleHeight > 0 else { return }
        let minimumOffsetY = -collectionView.contentInset.top
        let maximumOffsetY = max(
            minimumOffsetY,
            collectionView.contentSize.height - collectionView.bounds.height + collectionView.contentInset.bottom)
        let targetOffsetY = min(collectionView.contentOffset.y + visibleHeight, maximumOffsetY)
        guard targetOffsetY > collectionView.contentOffset.y else { return }
        collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: targetOffsetY), animated: true)
    }
}

extension BarrageEmojiPanelView: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { emojis.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell
    {
        guard
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: BarrageEmojiCell.reuseIdentifier, for: indexPath) as? BarrageEmojiCell
        else { return UICollectionViewCell() }
        cell.bind(emojis[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(emojis[indexPath.item])
    }

    func collectionView(
        _ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let width = max(
            0, (collectionView.bounds.width - Constants.gridHorizontalInset * 2) / CGFloat(Constants.columnCount))
        return CGSize(width: width, height: Constants.itemSize.height)
    }
}

private final class BarrageEmojiCell: UICollectionViewCell {
    static let reuseIdentifier = "BarrageEmojiCell"

    private let imageView = UIImageView()
    private let fallbackLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFit
        fallbackLabel.font = BarrageEmojiPanelStyle.fallbackFont
        fallbackLabel.textColor = BarrageEmojiPanelStyle.fallbackForeground
        fallbackLabel.textAlignment = .center
        fallbackLabel.numberOfLines = 2
        fallbackLabel.lineBreakMode = .byCharWrapping
        [imageView, fallbackLabel].forEach(contentView.addSubview)
        imageView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(BarrageEmojiPanelView.Constants.itemSize)
        }
        fallbackLabel.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(BarrageEmojiPanelView.Constants.itemSize)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageView.image = nil
        imageView.isHidden = true
        fallbackLabel.text = nil
        fallbackLabel.isHidden = true
        isSelected = false
    }

    func bind(_ emoji: BarrageEmoji) {
        let image = LiveKitResources.image(named: emoji.assetName)
        imageView.image = image
        imageView.isHidden = image == nil
        fallbackLabel.text = image == nil ? emoji.token : nil
        fallbackLabel.isHidden = image != nil
        isSelected = false
    }
}

private enum BarrageEmojiPanelStyle {
    static let background = UIColor(red: 0.965, green: 0.965, blue: 0.973, alpha: 1)
    static let titleForeground = UIColor.black.withAlphaComponent(0.45)
    static let titleFont = UIFont.systemFont(ofSize: 12, weight: .regular)
    static let deleteDisabledForeground = UIColor.black.withAlphaComponent(0.18)
    static let deleteBackground = UIColor(red: 228 / 255, green: 230 / 255, blue: 235 / 255, alpha: 1)
    static let sendFont = UIFont.systemFont(ofSize: 14, weight: .medium)
    static let fallbackForeground = UIColor.black.withAlphaComponent(0.45)
    static let fallbackFont = UIFont.systemFont(ofSize: 8, weight: .regular)
}
