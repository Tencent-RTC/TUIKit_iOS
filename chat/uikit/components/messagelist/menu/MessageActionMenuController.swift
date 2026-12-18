import Foundation
import UIKit
import SnapKit
import AtomicXCore

final class MessageActionMenuController: NSObject {
    static let shared = MessageActionMenuController()

    private enum Metric {
        static let menuCornerRadius = CGFloat(RadiusScheme.smallRadius)
        static let arrowWidth: CGFloat = 16
        static let arrowHeight: CGFloat = 8

        static let columns = 5
        static let pageRows = 2

        static let cellWidth = MetricsScheme.menuItemSize
        static let cellHeight = MetricsScheme.menuItemSize

        static let auxiliaryCellWidth = MetricsScheme.menuItemSize
        static let auxiliaryCellHeight = MetricsScheme.menuItemSize

        static let pagePadding = CGFloat(SpacingScheme.smallSpacing)
        static let pageVerticalPadding = CGFloat(SpacingScheme.iconTextSpacing)

        static let rowDividerHeight: CGFloat = 0
        static let rowDividerSideMargin = CGFloat(SpacingScheme.smallSpacing)
        // Divider between the quick-reaction row and the action grid: white @ 8% (02-05 #271:92).
        static let reactionDividerAlpha: CGFloat = 0.08
        static let screenPadding = CGFloat(SpacingScheme.smallSpacing)
        static let bubbleSpacing = CGFloat(SpacingScheme.iconTextSpacing)
        static let minEdgeSpacing = CGFloat(SpacingScheme.smallSpacing)

        static let indicatorDotSize: CGFloat = 6
        static let indicatorDotSpacing = CGFloat(SpacingScheme.iconTextSpacing)
        static let indicatorVerticalPadding = CGFloat(SpacingScheme.smallSpacing)
        static var indicatorAreaHeight: CGFloat {
            return indicatorDotSize + indicatorVerticalPadding * 2
        }

        static let overlayAlpha: CGFloat = 0.001
        static let menuAppearDuration: TimeInterval = 0.2
        static let menuAppearScale: CGFloat = 0.95
    }

    private enum MenuStyle {
        case message
        case auxiliary

        var cellWidth: CGFloat {
            switch self {
            case .message: return Metric.cellWidth
            case .auxiliary: return Metric.auxiliaryCellWidth
            }
        }

        var cellHeight: CGFloat {
            switch self {
            case .message: return Metric.cellHeight
            case .auxiliary: return Metric.auxiliaryCellHeight
            }
        }

        var buttonMetrics: MessageActionMenuButtonMetrics {
            switch self {
            case .message: return .standard
            case .auxiliary: return .compact
            }
        }
    }

    private struct MenuContentLayout {
        let view: UIView
        let cardWidth: CGFloat
        let height: CGFloat
    }

    private var overlayView: UIView?

    private weak var menuBubbleView: UIView?

    private var collapsedContentSize: CGSize = .zero

    /// Per-presentation cell width: min(design width, available width / columns), so the
    /// card always fits on narrow screens (02-05 design width is 64).
    private var resolvedCellWidth: CGFloat = Metric.cellWidth

    // MARK: - Public

    func show(for message: MessageInfo,
              bubbleFrameInWindow: CGRect,
              config: ChatMessageListConfig,
              conversationID: String,
              auxiliaryHiddenIDs: Set<String> = [],
              source: AnyObject? = nil) {
        let actions = MessageActionMenuProvider.visibleActions(
            for: message,
            config: config,
            conversationID: conversationID,
            auxiliaryHiddenIDs: auxiliaryHiddenIDs,
            source: source
        )
        guard !actions.isEmpty else { return }
        let showReactionEntry = config._isSupportReaction
            && message.status == .sendSuccess
            && !EmojiManager.shared.getPickerEmojis().isEmpty
        presentMenu(
            actions: actions,
            message: message,
            anchorFrameInWindow: bubbleFrameInWindow,
            hasReactionEntry: showReactionEntry,
            style: .message,
            source: source
        )
    }

    func showAuxiliaryMenu(actions: [MessageActionMenuAction],
                           message: MessageInfo,
                           anchorFrameInWindow: CGRect,
                           source: AnyObject? = nil) {
        presentMenu(
            actions: actions,
            message: message,
            anchorFrameInWindow: anchorFrameInWindow,
            hasReactionEntry: false,
            style: .auxiliary,
            source: source
        )
    }

    private func presentMenu(actions: [MessageActionMenuAction],
                             message: MessageInfo,
                             anchorFrameInWindow: CGRect,
                             hasReactionEntry: Bool,
                             style: MenuStyle,
                             source: AnyObject?) {
        guard let window = (source as? UIView)?.window ?? Self.keyWindow(), !actions.isEmpty else { return }
        dismiss()
        resolvedCellWidth = Self.resolveCellWidth(style: style, availableWidth: window.bounds.width)

        let overlay = MessageActionMenuOverlayView(frame: window.bounds)
        overlay.backgroundColor = UIColor.black.withAlphaComponent(Metric.overlayAlpha)
        overlay.onPassThroughTouch = { [weak self, weak overlay] in
            guard let self, let overlay, self.overlayView === overlay else { return }
            self.dismiss()
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleOverlayTap))
        tap.delegate = self
        overlay.addGestureRecognizer(tap)
        window.addSubview(overlay)
        overlayView = overlay

        let menuView = buildMenuView(
            actions: actions,
            message: message,
            hasReactionEntry: hasReactionEntry,
            style: style,
            source: source
        )
        overlay.addSubview(menuView)
        menuBubbleView = menuView
        layoutMenu(menuView, around: anchorFrameInWindow, in: overlay)
        animateIn(menuView)
    }

    func dismiss() {
        overlayView?.removeFromSuperview()
        overlayView = nil
        menuBubbleView = nil
    }

    // MARK: - Helpers

    private override init() {
        super.init()
    }

    private func buildMenuView(actions: [MessageActionMenuAction],
                               message: MessageInfo,
                               hasReactionEntry: Bool,
                               style: MenuStyle,
                               source: AnyObject?) -> MessageActionMenuBubbleView {
        let bubble = MessageActionMenuBubbleView()
        let menuContent = buildMenuContent(
            actions: actions,
            message: message,
            forceFullColumns: hasReactionEntry,
            style: style
        )
        let switchArea = UIStackView()
        switchArea.axis = .vertical
        switchArea.spacing = 0
        switchArea.alignment = .center

        var contentHeight = menuContent.height
        if hasReactionEntry {
            let panel = ReactionEmojiPanelView(message: message)
            panel.onMore = { [weak self, weak source] in
                self?.dismiss()
                ReactionEmojiPickerViewController.present(message: message, source: source)
            }
            panel.onToggleEmoji = { [weak self, weak source] emoji in
                guard let self = self, let name = emoji.name else { return }
                self.dismiss()
                let hasReacted = message.reactionList.contains { $0.reactionID == name && $0.reactedByMyself }
                if !hasReacted {
                    EmojiManager.shared.addRecentEmoji(emoji, groupID: EmojiManager.shared.reactionGroupID())
                }
                NotificationCenter.default.post(
                    name: NSNotification.Name("messageReactionToggle"),
                    object: source,
                    userInfo: ["message": message, "reactionID": name]
                )
            }
            switchArea.addArrangedSubview(panel)
            panel.snp.makeConstraints { make in
                make.width.equalTo(menuContent.cardWidth)
            }
            let divider = UIView()
            divider.backgroundColor = TUIChatKitTheme.colors.textColorFloating.withAlphaComponent(Metric.reactionDividerAlpha)
            switchArea.addArrangedSubview(divider)
            divider.snp.makeConstraints { make in
                make.width.equalTo(menuContent.cardWidth - Metric.pagePadding * 2)
                make.height.equalTo(MetricsScheme.hairline)
            }
            contentHeight += ReactionEmojiPanelView.rowHeight + MetricsScheme.hairline
        }
        switchArea.addArrangedSubview(menuContent.view)
        menuContent.view.snp.makeConstraints { make in
            make.width.equalTo(menuContent.cardWidth)
            make.height.equalTo(menuContent.height)
        }
        collapsedContentSize = CGSize(width: menuContent.cardWidth, height: contentHeight)

        bubble.setContent(switchArea)
        return bubble
    }

    private func buildMenuContent(actions: [MessageActionMenuAction],
                                  message: MessageInfo,
                                  forceFullColumns: Bool,
                                  style: MenuStyle) -> MenuContentLayout {
        let pageSize = Metric.columns * Metric.pageRows
        let pages = actions.chunked(into: pageSize)
        if pages.count <= 1 {
            let items = pages.first ?? []
            let columnCount = forceFullColumns ? Metric.columns : max(1, min(items.count, Metric.columns))
            let cardWidth = resolvedCellWidth * CGFloat(columnCount) + Metric.pagePadding * 2
            let pageView = buildMenuPage(items: items, columnCount: columnCount, message: message, style: style)
            let height = menuPageHeight(rowCount: max(1, (items.count + columnCount - 1) / columnCount), style: style)
            pageView.frame = CGRect(x: 0, y: 0, width: cardWidth, height: height)
            return MenuContentLayout(view: pageView, cardWidth: cardWidth, height: height)
        }

        let columnCount = Metric.columns
        let cardWidth = resolvedCellWidth * CGFloat(columnCount) + Metric.pagePadding * 2
        let pagerHeight = menuPageHeight(rowCount: Metric.pageRows, style: style)
        let pagerView = MessageActionMenuPager(
            pages: pages,
            columnCount: columnCount,
            cardWidth: cardWidth,
            pagerHeight: pagerHeight,
            pageBuilder: { [weak self] items in
                guard let self = self else { return UIView() }
                return self.buildMenuPage(items: items, columnCount: columnCount, message: message, style: style)
            }
        )
        let totalHeight = pagerHeight + Metric.indicatorAreaHeight
        pagerView.frame = CGRect(x: 0, y: 0, width: cardWidth, height: totalHeight)
        return MenuContentLayout(view: pagerView, cardWidth: cardWidth, height: totalHeight)
    }

    private static func resolveCellWidth(style: MenuStyle, availableWidth: CGFloat) -> CGFloat {
        let available = availableWidth - Metric.screenPadding * 2 - Metric.pagePadding * 2
        guard available > 0 else { return 1 }
        return max(1, min(style.cellWidth, floor(available / CGFloat(Metric.columns))))
    }

    private func menuPageHeight(rowCount: Int, style: MenuStyle) -> CGFloat {
        let rows = max(1, rowCount)
        return Metric.pageVerticalPadding * 2 + style.cellHeight * CGFloat(rows)
    }

    private func buildMenuPage(items: [MessageActionMenuAction],
                               columnCount: Int,
                               message: MessageInfo,
                               style: MenuStyle) -> UIView {
        let rows = items.chunked(into: columnCount)
        let page = UIStackView()
        page.axis = .vertical
        page.spacing = 0
        page.alignment = .leading
        page.layoutMargins = UIEdgeInsets(
            top: Metric.pageVerticalPadding,
            left: Metric.pagePadding,
            bottom: Metric.pageVerticalPadding,
            right: Metric.pagePadding
        )
        page.isLayoutMarginsRelativeArrangement = true

        let contentWidth = resolvedCellWidth * CGFloat(columnCount)
        for rowItems in rows {
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.spacing = 0
            rowStack.alignment = .center
            for action in rowItems {
                rowStack.addArrangedSubview(makeButton(action: action, message: message, style: style))
            }
            for _ in rowItems.count ..< columnCount {
                let spacer = UIView()
                spacer.snp.makeConstraints { make in
                    make.width.equalTo(resolvedCellWidth)
                    make.height.equalTo(style.cellHeight)
                }
                rowStack.addArrangedSubview(spacer)
            }
            rowStack.snp.makeConstraints { make in
                make.width.equalTo(contentWidth)
            }
            page.addArrangedSubview(rowStack)
        }
        return page
    }

    private func makeButton(action: MessageActionMenuAction,
                            message: MessageInfo,
                            style: MenuStyle) -> UIControl {
        let control = MessageActionMenuButton(action: action, metrics: style.buttonMetrics) { [weak self] in
            guard let self = self else { return }
            self.dismiss()
            action.handler(message, MessageActionStore.create(message: message))
        }
        control.snp.makeConstraints { make in
            make.width.equalTo(resolvedCellWidth)
            make.height.equalTo(style.cellHeight)
        }
        return control
    }

    private func layoutMenu(_ menuView: MessageActionMenuBubbleView,
                            around bubbleFrame: CGRect,
                            in overlay: UIView) {
        overlay.layoutIfNeeded()
        let menuWidth = collapsedContentSize.width

        let menuHeight = collapsedContentSize.height + Metric.arrowHeight

        let safeTop = overlay.safeAreaInsets.top
        let safeBottom = overlay.safeAreaInsets.bottom
        let overlayWidth = overlay.bounds.width
        let overlayHeight = overlay.bounds.height

        let spaceAbove = bubbleFrame.minY - safeTop
        let showAbove = spaceAbove >= (menuHeight + Metric.bubbleSpacing + Metric.minEdgeSpacing)

        let bubbleCenterX = bubbleFrame.midX
        var menuX = bubbleCenterX - menuWidth / 2
        let maxMenuX = overlayWidth - Metric.screenPadding - menuWidth
        if maxMenuX < Metric.screenPadding {
            // Not enough room for the side paddings: center instead of clamping into an empty range.
            menuX = (overlayWidth - menuWidth) / 2
        } else {
            menuX = max(Metric.screenPadding, min(menuX, maxMenuX))
        }
        let arrowOffsetX = bubbleCenterX - (menuX + menuWidth / 2)

        let menuY: CGFloat
        if showAbove {
            menuY = max(safeTop + Metric.minEdgeSpacing,
                        bubbleFrame.minY - Metric.bubbleSpacing - menuHeight)
        } else {
            let below = bubbleFrame.maxY + Metric.bubbleSpacing
            menuY = min(below, overlayHeight - safeBottom - Metric.minEdgeSpacing - menuHeight)
        }

        menuView.frame = CGRect(x: menuX, y: menuY, width: menuWidth, height: menuHeight)
        menuView.setArrow(showAbove: showAbove)
        menuView.setArrowOffset(arrowOffsetX)
        menuView.layoutIfNeeded()
    }

    private func animateIn(_ menuView: UIView) {
        menuView.alpha = 0
        menuView.transform = CGAffineTransform(scaleX: Metric.menuAppearScale, y: Metric.menuAppearScale)
        UIView.animate(withDuration: Metric.menuAppearDuration, delay: 0, options: [.curveEaseOut]) {
            menuView.alpha = 1
            menuView.transform = .identity
        }
    }

    @objc private func handleOverlayTap() {
        dismiss()
    }

    private static func keyWindow() -> UIWindow? {
        return UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow }) ?? UIApplication.shared.windows.first
    }
}

// MARK: - UIGestureRecognizerDelegate

extension MessageActionMenuController: UIGestureRecognizerDelegate {

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let menu = menuBubbleView else { return true }
        let point = touch.location(in: menu)
        return !menu.bounds.contains(point)
    }
}

private final class MessageActionMenuOverlayView: UIView {
    var onPassThroughTouch: (() -> Void)?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hitView = super.hitTest(point, with: event)
        guard hitView === self,
              event?.type == .touches,
              let window,
              underlyingView(at: convert(point, to: window), in: window, with: event)?.isInsideMessageInputView == true
        else {
            return hitView
        }
        DispatchQueue.main.async { [weak self] in
            self?.onPassThroughTouch?()
        }
        return nil
    }

    private func underlyingView(at point: CGPoint, in window: UIWindow, with event: UIEvent?) -> UIView? {
        guard let index = window.subviews.firstIndex(where: { $0 === self }) else { return nil }
        for subview in window.subviews[..<index].reversed() {
            if let view = subview.hitTest(subview.convert(point, from: window), with: event) {
                return view
            }
        }
        return nil
    }
}

private extension UIView {
    var isInsideMessageInputView: Bool {
        var current: UIView? = self
        while let view = current {
            if view is MessageInputView {
                return true
            }
            current = view.superview
        }
        return false
    }
}

// MARK: - 分页菜单容器（横向翻页 + 页码圆点）

private final class MessageActionMenuPager: UIView, UIScrollViewDelegate {
    private static let indicatorDotSize: CGFloat = 6

    private static let indicatorDotSpacing = CGFloat(SpacingScheme.iconTextSpacing)

    private static let indicatorVerticalPadding = CGFloat(SpacingScheme.smallSpacing)

    private static let indicatorInactiveAlpha: CGFloat = 64.0 / 255.0

    private let scrollView = UIScrollView()

    private let pagesStack = UIStackView()

    private let indicatorStack = UIStackView()

    private var indicatorDots: [UIView] = []

    private var pageCount = 0

    private var hasAppliedInitialPage = false

    init(pages: [[MessageActionMenuAction]],
         columnCount: Int,
         cardWidth: CGFloat,
         pagerHeight: CGFloat,
         pageBuilder: ([MessageActionMenuAction]) -> UIView) {
        pageCount = pages.count
        super.init(frame: .zero)

        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = self
        pagesStack.axis = .horizontal
        pagesStack.spacing = 0

        addSubview(scrollView)
        scrollView.addSubview(pagesStack)
        for pageItems in pages {
            let pageView = pageBuilder(pageItems)
            pagesStack.addArrangedSubview(pageView)
            pageView.snp.makeConstraints { make in
                make.width.equalTo(cardWidth)
                make.height.equalTo(pagerHeight)
            }
        }
        scrollView.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(pagerHeight)
        }
        pagesStack.snp.makeConstraints { make in
            make.edges.equalToSuperview()
            make.height.equalToSuperview()
        }

        indicatorStack.axis = .horizontal
        indicatorStack.spacing = Self.indicatorDotSpacing
        indicatorStack.alignment = .center
        addSubview(indicatorStack)
        indicatorStack.snp.makeConstraints { make in
            make.top.equalTo(scrollView.snp.bottom)
                .offset(Self.indicatorVerticalPadding)
            make.centerX.equalToSuperview()
            make.height.equalTo(Self.indicatorDotSize)
        }
        buildIndicatorDots()
        updateIndicator(currentPage: 0)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !hasAppliedInitialPage, bounds.width > 0 else { return }
        hasAppliedInitialPage = true
        guard effectiveUserInterfaceLayoutDirection == .rightToLeft else { return }
        let maxOffsetX = max(0, scrollView.contentSize.width - scrollView.bounds.width)
        scrollView.setContentOffset(CGPoint(x: maxOffsetX, y: 0), animated: false)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.bounds.width > 0 else { return }
        let rawPage = Int((scrollView.contentOffset.x / scrollView.bounds.width).rounded())
        let page = effectiveUserInterfaceLayoutDirection == .rightToLeft ? pageCount - 1 - rawPage : rawPage
        updateIndicator(currentPage: page)
    }

    private func buildIndicatorDots() {
        for _ in 0 ..< pageCount {
            let dot = UIView()
            dot.layer.cornerRadius = Self.indicatorDotSize / 2
            dot.snp.makeConstraints { make in
                make.width.height.equalTo(Self.indicatorDotSize)
            }
            indicatorStack.addArrangedSubview(dot)
            indicatorDots.append(dot)
        }
    }

    private func updateIndicator(currentPage: Int) {
        let activeColor = TUIChatKitTheme.colors.textColorFloating
        for (index, dot) in indicatorDots.enumerated() {
            dot.backgroundColor = activeColor.withAlphaComponent(
                index == currentPage ? 1.0 : Self.indicatorInactiveAlpha
            )
        }
    }
}

// MARK: - 菜单气泡容器（圆角 + 箭头 + 阴影）

final class MessageActionMenuBubbleView: UIView {
    private let contentContainer = UIView()

    private let shapeLayer = CAShapeLayer()

    private var showAbove = true

    private var arrowOffsetX: CGFloat = 0

    private enum Metric {
        static let cornerRadius = CGFloat(RadiusScheme.smallRadius)
        static let arrowWidth: CGFloat = 16
        static let arrowHeight: CGFloat = 8

        static let contentTopPadding: CGFloat = 0
        static let contentBottomPadding: CGFloat = 0
        static let contentSidePadding: CGFloat = 0

        static let shadowAlpha: CGFloat = 0.2
        static let shadowRadius: CGFloat = 8
        static let shadowOffset = CGSize(width: 0, height: 2)
        static let minBubbleWidth: CGFloat = 60
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.addSublayer(shapeLayer)
        shapeLayer.fillColor = TUIChatKitTheme.colors.floatingColorDefault.resolvedColor(with: traitCollection).cgColor
        layer.shadowColor = UIColor(white: 0, alpha: Metric.shadowAlpha).cgColor
        layer.shadowRadius = Metric.shadowRadius
        layer.shadowOpacity = 1
        layer.shadowOffset = Metric.shadowOffset
        addSubview(contentContainer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setContent(_ content: UIView) {
        contentContainer.addSubview(content)

        content.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
        }
    }

    func setArrow(showAbove: Bool) {
        self.showAbove = showAbove
        setNeedsLayout()
    }

    func setArrowOffset(_ offset: CGFloat) {
        arrowOffsetX = offset
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let topInset = (showAbove ? 0 : Metric.arrowHeight) + Metric.contentTopPadding
        let bottomInset = (showAbove ? Metric.arrowHeight : 0) + Metric.contentBottomPadding
        contentContainer.frame = CGRect(
            x: Metric.contentSidePadding,
            y: topInset,
            width: bounds.width - Metric.contentSidePadding * 2,
            height: bounds.height - topInset - bottomInset
        )
        shapeLayer.path = bubblePath().cgPath
        layer.shadowPath = shapeLayer.path
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        shapeLayer.fillColor = TUIChatKitTheme.colors.floatingColorDefault.resolvedColor(with: traitCollection).cgColor
    }

    override func systemLayoutSizeFitting(_ targetSize: CGSize) -> CGSize {
        let contentSize = contentContainer.subviews.first?
            .systemLayoutSizeFitting(UIView.layoutFittingCompressedSize) ?? .zero
        let width = contentSize.width + Metric.contentSidePadding * 2
        let height = contentSize.height + Metric.contentTopPadding + Metric.contentBottomPadding + Metric.arrowHeight
        return CGSize(width: max(width, Metric.minBubbleWidth), height: height)
    }

    private func bubblePath() -> UIBezierPath {
        let rect = bounds
        let arrowHeight = Metric.arrowHeight
        guard rect.width > 0, rect.height > arrowHeight else {
            return UIBezierPath()
        }
        let bodyHeight = rect.height - arrowHeight
        let radius = min(Metric.cornerRadius, min(rect.width, bodyHeight) / 2)
        let arrowHalfWidth = min(Metric.arrowWidth / 2, max(0, rect.width / 2 - radius))
        let limit = max(0, rect.width / 2 - radius - arrowHalfWidth)
        let clampedOffsetX = max(-limit, min(arrowOffsetX, limit))
        let centerX = rect.width / 2 + clampedOffsetX
        let path = UIBezierPath()

        if showAbove {
            let bodyBottom = rect.maxY - arrowHeight
            let bodyRect = CGRect(x: 0, y: 0, width: rect.width, height: bodyBottom)
            path.append(UIBezierPath(roundedRect: bodyRect, cornerRadius: radius))
            let arrow = UIBezierPath()
            arrow.move(to: CGPoint(x: centerX - arrowHalfWidth, y: bodyBottom))
            arrow.addLine(to: CGPoint(x: centerX, y: rect.maxY))
            arrow.addLine(to: CGPoint(x: centerX + arrowHalfWidth, y: bodyBottom))
            arrow.close()
            path.append(arrow)
        } else {
            let bodyRect = CGRect(x: 0, y: arrowHeight, width: rect.width, height: bodyHeight)
            path.append(UIBezierPath(roundedRect: bodyRect, cornerRadius: radius))
            let arrow = UIBezierPath()
            arrow.move(to: CGPoint(x: centerX - arrowHalfWidth, y: arrowHeight))
            arrow.addLine(to: CGPoint(x: centerX, y: rect.minY))
            arrow.addLine(to: CGPoint(x: centerX + arrowHalfWidth, y: arrowHeight))
            arrow.close()
            path.append(arrow)
        }
        return path
    }
}

// MARK: - 单个动作按钮（图标 + 文案）

struct MessageActionMenuButtonMetrics {
    let iconSize: CGFloat
    let iconTopMargin: CGFloat
    let iconTitleSpacing: CGFloat
    let titleBottomMargin: CGFloat

    static let standard = MessageActionMenuButtonMetrics(
        iconSize: 22,
        iconTopMargin: 10,
        iconTitleSpacing: 6,
        titleBottomMargin: CGFloat(SpacingScheme.iconTextSpacing)
    )

    static let compact = standard
}

final class MessageActionMenuButton: UIControl {
    private static let titleMaxLines = 2

    private let iconView = UIImageView()

    private let titleLabel = UILabel()

    private let tapHandler: () -> Void

    init(action: MessageActionMenuAction, metrics: MessageActionMenuButtonMetrics, tapHandler: @escaping () -> Void) {
        self.tapHandler = tapHandler
        super.init(frame: .zero)
        buildUI(action: action, metrics: metrics)
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildUI(action: MessageActionMenuAction, metrics: MessageActionMenuButtonMetrics) {
        let colors = TUIChatKitTheme.colors
        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = colors.textColorFloating
        iconView.image = Self.icon(named: action.iconName, fallback: action.systemIconFallback)
        titleLabel.font = FontScheme.fontCaption
        titleLabel.textColor = colors.textColorFloating
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = Self.titleMaxLines
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.text = action.label

        addSubview(iconView)
        addSubview(titleLabel)

        iconView.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(metrics.iconTopMargin)
            make.centerX.equalToSuperview()
            make.width.height.equalTo(metrics.iconSize)
        }
        titleLabel.snp.makeConstraints { make in
            make.top.equalTo(iconView.snp.bottom).offset(metrics.iconTitleSpacing)
            make.leading.trailing.equalToSuperview()
            make.bottom.lessThanOrEqualToSuperview().offset(-metrics.titleBottomMargin)
        }
    }

    private static func icon(named name: String, fallback: String) -> UIImage? {
        if !name.isEmpty,
           let image = AtomicXChatResources.image(named: name) {
            return image.withRenderingMode(.alwaysTemplate)
        }
        return UIImage(systemName: fallback)
    }

    @objc private func handleTap() {
        tapHandler()
    }
}

// MARK: - 数组分块工具

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}