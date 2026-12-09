import AtomicXCore
import UIKit

/// A separate presentation for the new home, preserving the legacy list's layout and behavior.
final class LiveHomeListView: UIView {
    var onSelectLive: ((LiveInfo) -> Void)?

    var onRefresh: (() -> Void)?
    var onLoadMore: (() -> Void)?

    private var state = LiveHomeListStore.State()
    private let collectionView: UICollectionView
    private let refreshControl = UIRefreshControl()
    private let statusStack = UIStackView()
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let statusLabel = UILabel()
    private let retryButton = UIButton(type: .system)
    private var liveList: [LiveInfo] = []
    private var isActive = true
    private var lastLayoutWidth: CGFloat = 0

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 12
        layout.sectionInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)
        configureUI()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if lastLayoutWidth != collectionView.bounds.width {
            lastLayoutWidth = collectionView.bounds.width
            collectionView.collectionViewLayout.invalidateLayout()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        for case let cell as LiveHomeItemView in collectionView.visibleCells {
            if window == nil { cell.cancelImageRequests() } else if isActive { cell.resumeImageRequests() }
        }
    }

    var firstVisibleLiveID: String? {
        guard let index = collectionView.indexPathsForVisibleItems.map(\.item).min(), liveList.indices.contains(index)
        else { return liveList.first?.liveID }
        return liveList[index].liveID
    }

    func transitionSource(for liveID: String) -> LiveHomeCardTransitionSource? {
        guard let window, let index = liveList.firstIndex(where: { $0.liveID == liveID }),
            let cell = collectionView.cellForItem(at: IndexPath(item: index, section: 0)) as? LiveHomeItemView
        else { return nil }
        let visibleFrame = cell.contentView.convert(cell.contentView.bounds, to: window).intersection(
            collectionView.convert(collectionView.bounds, to: window)
        ).intersection(convert(bounds, to: window)).intersection(window.bounds)
        guard !visibleFrame.isNull, !visibleFrame.isEmpty else { return nil }
        return cell.transitionSource(visibleFrameInWindow: visibleFrame)
    }

    func setActive(_ active: Bool) {
        isActive = active
        if !active {
            for case let cell as LiveHomeItemView in collectionView.visibleCells { cell.cancelImageRequests() }
        } else {
            for case let cell as LiveHomeItemView in collectionView.visibleCells { cell.resumeImageRequests() }
        }
    }

    private func configureUI() {
        backgroundColor = UIColor(red: CGFloat(15) / 255, green: CGFloat(18) / 255, blue: CGFloat(26) / 255, alpha: 1)
        collectionView.backgroundColor = backgroundColor
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.alwaysBounceVertical = true
        collectionView.showsVerticalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(LiveHomeItemView.self, forCellWithReuseIdentifier: LiveHomeItemView.reuseIdentifier)
        collectionView.register(
            LiveHomeListFooterView.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionFooter,
            withReuseIdentifier: LiveHomeListFooterView.reuseIdentifier)
        refreshControl.tintColor = UIColor(white: 1, alpha: 0.7)
        refreshControl.addTarget(self, action: #selector(refresh), for: .valueChanged)
        collectionView.refreshControl = refreshControl
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collectionView)

        activityIndicator.color = UIColor(white: 1, alpha: 0.7)
        activityIndicator.hidesWhenStopped = true
        statusLabel.font = .systemFont(ofSize: 14)
        statusLabel.textColor = UIColor(white: 1, alpha: 0.68)
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        retryButton.setTitle("home.live.retry".localized, for: .normal)
        retryButton.setTitleColor(.white, for: .normal)
        retryButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        retryButton.addTarget(self, action: #selector(refresh), for: .touchUpInside)
        statusStack.axis = .vertical
        statusStack.alignment = .center
        statusStack.spacing = 12
        [activityIndicator, statusLabel, retryButton].forEach(statusStack.addArrangedSubview)
        statusStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(statusStack)

        NSLayoutConstraint.activate([
            collectionView.leadingAnchor.constraint(equalTo: leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: trailingAnchor),
            collectionView.topAnchor.constraint(equalTo: topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: bottomAnchor),
            statusStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            statusStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            statusStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            retryButton.heightAnchor.constraint(equalToConstant: 44),
            retryButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 100),
        ])
    }

    @objc private func refresh() {
        guard isActive, !state.isLoading else {
            if state.requestKind != .refresh { refreshControl.endRefreshing() }
            return
        }
        onRefresh?()
    }

    private func loadMore() {
        guard isActive, !liveList.isEmpty, !state.isLoading, state.canLoadMore else { return }
        onLoadMore?()
    }

    private func retry() { if state.failedRequest == .loadMore { loadMore() } else { refresh() } }

    func render(_ state: LiveHomeListStore.State) {
        let needsReload = self.state.revision != state.revision
        self.state = state
        liveList = state.liveList
        if !state.isLoading { refreshControl.endRefreshing() }
        // Updating while hidden also keeps the grid ready for a mode switch after preview pagination.
        if needsReload { collectionView.reloadData() }
        statusStack.isHidden = !liveList.isEmpty
        if state.isLoading {
            activityIndicator.startAnimating()
            statusLabel.text = "home.live.loading".localized
        } else {
            activityIndicator.stopAnimating()
            statusLabel.text = (state.errorMessage == nil ? "home.live.empty" : "home.live.error").localized
        }
        retryButton.isHidden = state.isLoading || state.errorMessage == nil
        for case let footer as LiveHomeListFooterView in collectionView.visibleSupplementaryViews(
            ofKind: UICollectionView.elementKindSectionFooter)
        { configureFooter(footer) }
    }

    private func configureFooter(_ footer: LiveHomeListFooterView) {
        let key: String
        if state.isLoading {
            key = "home.live.loading_more"
        } else if state.failedRequest == .refresh {
            key = "home.live.refresh_error"
        } else if state.failedRequest == .loadMore {
            key = "home.live.load_more_error"
        } else {
            key = state.canLoadMore ? "home.live.load_more" : "home.live.no_more"
        }
        footer.update(text: key.localized, isLoading: state.isLoading)
        footer.onTap = { [weak self] in
            guard let self else { return }
            if self.state.failedRequest != nil { self.retry() } else { self.loadMore() }
        }
        footer.isUserInteractionEnabled = !state.isLoading && (state.failedRequest != nil || state.canLoadMore)
    }
}

extension LiveHomeListView: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        liveList.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell
    {
        guard
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: LiveHomeItemView.reuseIdentifier, for: indexPath) as? LiveHomeItemView
        else { return UICollectionViewCell() }
        cell.bind(liveList[indexPath.item], loadImages: isActive)
        return cell
    }

    func collectionView(
        _ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath
    ) -> UICollectionReusableView {
        guard
            let footer = collectionView.dequeueReusableSupplementaryView(
                ofKind: kind, withReuseIdentifier: LiveHomeListFooterView.reuseIdentifier, for: indexPath)
                as? LiveHomeListFooterView
        else { return UICollectionReusableView() }
        configureFooter(footer)
        return footer
    }

    func collectionView(
        _ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let width = max(0, floor((collectionView.bounds.width - 34) / 2))
        return CGSize(width: width, height: width * 1.35)
    }

    func collectionView(
        _ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
        referenceSizeForFooterInSection section: Int
    ) -> CGSize { CGSize(width: collectionView.bounds.width, height: liveList.isEmpty ? 0 : 52) }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard liveList.indices.contains(indexPath.item) else { return }
        onSelectLive?(liveList[indexPath.item])
    }

    func collectionView(
        _ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath
    ) {
        guard isActive else { return }
        (cell as? LiveHomeItemView)?.resumeImageRequests()
    }

    func collectionView(
        _ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath
    ) { (cell as? LiveHomeItemView)?.cancelImageRequests() }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard window != nil, state.failedRequest == nil, scrollView.isDragging || scrollView.isDecelerating else {
            return
        }
        let remaining = scrollView.contentSize.height - scrollView.contentOffset.y - scrollView.bounds.height
        if remaining < 200 { loadMore() }
    }
}

private final class LiveHomeListFooterView: UICollectionReusableView {
    static let reuseIdentifier = "LiveHomeListFooterView"
    var onTap: (() -> Void)?
    private let button = UIButton(type: .system)
    private let indicator = UIActivityIndicatorView(style: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)
        button.titleLabel?.font = .systemFont(ofSize: 12)
        button.setTitleColor(UIColor(white: 1, alpha: 0.6), for: .normal)
        button.addTarget(self, action: #selector(didTap), for: .touchUpInside)
        indicator.color = UIColor(white: 1, alpha: 0.6)
        indicator.hidesWhenStopped = true
        let stack = UIStackView(arrangedSubviews: [indicator, button])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
            button.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(text: String, isLoading: Bool) {
        button.setTitle(text, for: .normal)
        button.isEnabled = !isLoading
        if isLoading { indicator.startAnimating() } else { indicator.stopAnimating() }
    }

    @objc private func didTap() { onTap?() }
}
