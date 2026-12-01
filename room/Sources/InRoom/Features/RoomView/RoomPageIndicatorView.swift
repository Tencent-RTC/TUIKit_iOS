import UIKit
import SnapKit

final class RoomPageIndicatorView: UIView {

    var onPreviousPage: (() -> Void)?
    var onNextPage: (() -> Void)?

    private static let animationDuration: TimeInterval = 0.16
    private static let autoHideDelay: TimeInterval = 2.5

    private var isVisible = false
    private var currentPage = 0
    private var pageCount = 0
    private var autoHideItem: DispatchWorkItem?

    private let pageIndicator = UIView()
    private let pageIndicatorLabel = UILabel()
    private let previousPageButton = UIButton(type: .custom)
    private let nextPageButton = UIButton(type: .custom)

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
        applyTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        return view is UIControl ? view : nil
    }

    func tapGesture() -> UITapGestureRecognizer {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleStageTap))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        return tap
    }

    func update(currentPage: Int, pageCount: Int) {
        self.currentPage = currentPage
        self.pageCount = pageCount
        pageIndicatorLabel.text = String(format: .roomPageNumberFormat, currentPage + 1, pageCount)
        let hasPrevious = currentPage > 0
        let hasNext = currentPage < pageCount - 1
        previousPageButton.isEnabled = hasPrevious
        nextPageButton.isEnabled = hasNext
        guard isVisible else { return }
        previousPageButton.alpha = hasPrevious ? 1 : 0.22
        nextPageButton.alpha = hasNext ? 1 : 0.22
    }

    func show() {
        guard pageCount > 1 else { return }
        isVisible = true
        for view in [previousPageButton, nextPageButton, pageIndicator] {
            view.isHidden = false
            view.layer.removeAllAnimations()
        }
        update(currentPage: currentPage, pageCount: pageCount)
        UIView.animate(withDuration: Self.animationDuration) {
            self.pageIndicator.alpha = 1
            self.previousPageButton.alpha = self.previousPageButton.isEnabled ? 1 : 0.22
            self.nextPageButton.alpha = self.nextPageButton.isEnabled ? 1 : 0.22
        }
        scheduleAutoHide()
    }

    func hide() {
        cancelAutoHide()
        isVisible = false
        let views: [UIView] = [previousPageButton, nextPageButton, pageIndicator]
        UIView.animate(withDuration: Self.animationDuration) {
            views.forEach { $0.alpha = 0 }
        } completion: { _ in
            views.forEach { $0.isHidden = true }
        }
    }

    @objc private func handleStageTap() {
        if isVisible { hide() } else { show() }
    }

    private func scheduleAutoHide() {
        cancelAutoHide()
        let item = DispatchWorkItem { [weak self] in self?.hide() }
        autoHideItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoHideDelay, execute: item)
    }

    private func cancelAutoHide() {
        autoHideItem?.cancel()
        autoHideItem = nil
    }

    private func setupViews() {
        previousPageButton.setImage(RoomKitResources.image(named: "roomkit_icon_page_arrow_prev"), for: .normal)
        nextPageButton.setImage(RoomKitResources.image(named: "roomkit_icon_page_arrow_next"), for: .normal)
        previousPageButton.accessibilityLabel = .roomPreviousPage
        nextPageButton.accessibilityLabel = .roomNextPage
        for button in [previousPageButton, nextPageButton] {
            button.layer.cornerRadius = 16
            button.isHidden = true
            button.alpha = 0
            button.addTarget(self, action: #selector(handlePageButtonTap(_:)), for: .touchUpInside)
        }

        pageIndicator.layer.cornerRadius = 8
        pageIndicator.isHidden = true
        pageIndicator.alpha = 0
        pageIndicator.isUserInteractionEnabled = false
        pageIndicator.addSubview(pageIndicatorLabel)
        pageIndicatorLabel.font = .systemFont(ofSize: 11, weight: .medium)
        pageIndicatorLabel.textAlignment = .center

        addSubview(previousPageButton)
        addSubview(nextPageButton)
        addSubview(pageIndicator)
        previousPageButton.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(8)
            $0.centerY.equalToSuperview()
            $0.size.equalTo(32)
        }
        nextPageButton.snp.makeConstraints {
            $0.trailing.equalToSuperview().offset(-8)
            $0.centerY.equalToSuperview()
            $0.size.equalTo(32)
        }
        pageIndicator.snp.makeConstraints {
            $0.centerX.equalToSuperview()
            $0.bottom.equalToSuperview().offset(-8)
            $0.height.equalTo(20)
        }
        pageIndicatorLabel.snp.makeConstraints {
            $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8))
        }
    }

    private func applyTheme() {
        pageIndicator.backgroundColor = UIColor.roomKitBgPageIndicator
        pageIndicatorLabel.textColor = UIColor.roomKitFgOnMedia
        for button in [previousPageButton, nextPageButton] {
            button.backgroundColor = UIColor.roomKitBgPageIndicator
        }
    }

    @objc private func handlePageButtonTap(_ sender: UIButton) {
        if sender === nextPageButton {
            onNextPage?()
        } else {
            onPreviousPage?()
        }
    }
}

extension RoomPageIndicatorView: UIGestureRecognizerDelegate {

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is UIControl)
    }
}

extension String {
    fileprivate static var roomPageNumberFormat: String {
        RoomKitResources.localizedString("roomkit.room_view.page_number")
    }
    fileprivate static var roomPreviousPage: String {
        RoomKitResources.localizedString("roomkit.room_view.prev_page")
    }
    fileprivate static var roomNextPage: String {
        RoomKitResources.localizedString("roomkit.room_view.next_page")
    }
}
