import TUIChatKit
import Combine
import UIKit

extension HomeTabBarController {
    // Multi-color selected icons (white glyph on a colored tile): the tile follows the selected tab color,
    // the white glyph stays white, so they are recolored instead of being tinted as a template.
    private static let duotoneSelectedIconNames: Set<String> = ["tab_setting"]

    internal func observeThemeChanges() {
        ThemeState.shared.$currentTheme
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateTabBarAppearance()
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateTabBarAppearance()
            }
            .store(in: &cancellables)
    }

    internal func synchronizeTabBarInterfaceStyle() {
        let style: UIUserInterfaceStyle
        switch ThemeState.shared.currentMode {
        case .light: style = .light
        case .dark: style = .dark
        case .system: style = .unspecified
        }
        if overrideUserInterfaceStyle != style {
            overrideUserInterfaceStyle = style
        }
        if customTabBar.overrideUserInterfaceStyle != style {
            customTabBar.overrideUserInterfaceStyle = style
        }
    }

    /// 自定义 tab 栏：均分铺满整行 + 顶部 0.5pt 分割线，颜色/字号全部取自主题，与 Android 一致。
    internal func updateTabBarAppearance() {
        synchronizeTabBarInterfaceStyle()
        let themeColors = ThemeState.shared.colors
        let titles = tabViewControllers.map { $0.tabBarItem.title ?? "" }
        if titles.count != customTabBar.itemCount {
            customTabBar.setTitles(titles)
        }
        let icons = Self.tabIconBaseNames.map { renderTabIcon(baseName: $0, selected: false) }
        let selectedIcons = Self.tabIconBaseNames.map { renderTabIcon(baseName: $0, selected: true) }
        customTabBar.setIcons(normal: icons, selected: selectedIcons)
        customTabBar.applyStyle(
            background: themeColors.bgColorBottomBar,
            divider: themeColors.strokeColorPrimary,
            normalTitleColor: themeColors.tabColorUnselected,
            selectedTitleColor: themeColors.tabColorSelected,
            titleFont: TUIChatKitTheme.fonts.fontTab
        )
        customTabBar.setSelectedIndex(selectedIndex)
        view.backgroundColor = themeColors.bgColorDefault
        refreshTabBarVisibility()
        refreshUnreadBadgesAfterTabLayout()
        if messageUnreadBadge.superview === customTabBar {
            customTabBar.bringSubviewToFront(messageUnreadBadge)
        }
    }

    private func renderTabIcon(baseName: String, selected: Bool) -> UIImage? {
        let selectedAsset = selected ? UIImage(named: baseName + "_selected") : nil
        if let selectedAsset, Self.duotoneSelectedIconNames.contains(baseName) {
            return selectedAsset.tintedKeepingWhite(ThemeState.shared.colors.tabColorSelected)
        }
        let maskImage = (selectedAsset ?? UIImage(named: baseName))?.cgImage
        guard let mask = maskImage else { return nil }
        let size = CGSize(width: Self.tabIconSize, height: Self.tabIconSize)
        let colors = ThemeState.shared.colors
        let fill = solidFillImage(size: size, color: selected ? colors.tabColorSelected : colors.tabColorUnselected)
        return maskedImage(fill: fill, mask: mask, size: size).withRenderingMode(.alwaysOriginal)
    }

    private func solidFillImage(size: CGSize, color: UIColor) -> UIImage {
        return UIGraphicsImageRenderer(size: size).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    private func maskedImage(fill: UIImage, mask: CGImage, size: CGSize) -> UIImage {
        return UIGraphicsImageRenderer(size: size).image { context in
            let cgContext = context.cgContext
            cgContext.translateBy(x: 0, y: size.height)
            cgContext.scaleBy(x: 1, y: -1)
            let rect = CGRect(origin: .zero, size: size)
            cgContext.clip(to: rect, mask: mask)
            if let fillImage = fill.cgImage {
                cgContext.draw(fillImage, in: rect)
            }
        }
    }


}
