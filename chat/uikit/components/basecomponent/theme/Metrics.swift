import UIKit

// UIKit Metrics from the Chat redesign token table (375x812 artboard, unit pt).
public let MetricsScheme = SemanticMetricsScheme()

public struct SemanticMetricsScheme {
    public let navBarH: CGFloat = 44
    public let tabBarH: CGFloat = 49
    public let convItemH: CGFloat = 72
    public let convAvatar: CGFloat = 48
    public let contactItemH: CGFloat = 56
    public let contactAvatar: CGFloat = 40
    public let settingCellH: CGFloat = 56
    public let groupGap: CGFloat = 8
    public let searchBarH: CGFloat = 36
    public let searchBarRadius: CGFloat = 6
    public let avatarRadius: CGFloat = 4
    public let chatAvatar: CGFloat = 40
    public let chatAvatarSpacing: CGFloat = 10
    public let chatCellSpacing: CGFloat = 16
    public let chatBubbleRadius: CGFloat = 4
    public let chatBubbleTailW: CGFloat = 6
    public let chatBubblePaddingV: CGFloat = 9
    public let chatBubblePaddingH: CGFloat = 12
    public let chatBubbleMaxW: CGFloat = 240
    // 文本内联表情（消息气泡、输入框）：对齐微信真机比例（表情主体 ≈ 1.3 倍汉字字面，步进 ≈ 1.4 倍），
    // 17pt 正文下表情主体约 20pt、步进 22pt，相邻几乎紧挨；240 宽气泡一行 9 个
    public let inlineEmojiSize: CGFloat = 22
    public let screenPaddingH: CGFloat = 16
    public let inputBarMinH: CGFloat = 56
    public let inputFieldMinH: CGFloat = 40
    public let inputFieldRadius: CGFloat = 4
    public let inputIconSize: CGFloat = 30
    public let morePanelItemSize: CGFloat = 64
    public let morePanelItemRadius: CGFloat = 12
    public let buttonH: CGFloat = 48
    public let buttonW: CGFloat = 184
    public let buttonRadius: CGFloat = 8
    public let smallButtonH: CGFloat = 30
    public let smallButtonRadius: CGFloat = 4
    public let dialogW: CGFloat = 300
    public let dialogRadius: CGFloat = 12
    public let sheetRadius: CGFloat = 12
    public let badgeH: CGFloat = 18
    public let menuItemSize: CGFloat = 64
    public let hairline: CGFloat = 0.5
}