import UIKit

private func roomKitDynamicColor(light: UInt32, dark: UInt32) -> UIColor {
    UIColor { traits in
        UIColor(argbHex: traits.userInterfaceStyle == .dark ? dark : light)
    }
}

extension UIColor {

    public static let roomKitFgPrimary = roomKitDynamicColor(light: 0xFF1C1B1C, dark: 0xFFF2F2F2)
    public static let roomKitFgSecondary = roomKitDynamicColor(light: 0xFF636263, dark: 0xFF9A9A9A)
    public static let roomKitFgTertiary = roomKitDynamicColor(light: 0xFF8E8D8E, dark: 0xFF6E6E6E)
    public static let roomKitFgIcon = roomKitDynamicColor(light: 0xFF3A393A, dark: 0xFFC6C6C6)
    public static let roomKitFgAvatar = roomKitDynamicColor(light: 0xFFFFFFFF, dark: 0xFFF2F2F2)
    public static let roomKitFgOnAccent = UIColor(argbHex: 0xFFFFFFFF)
    public static let roomKitFgOnMedia = UIColor(argbHex: 0xFFFFFFFF)
    public static let roomKitFgOnMediaMuted = UIColor(argbHex: 0xC7FFFFFF)

    public static let roomKitBgCanvas = roomKitDynamicColor(light: 0xFFF2F3F5, dark: 0xFF0A0A0A)
    public static let roomKitBgSurface = roomKitDynamicColor(light: 0xFFFFFFFF, dark: 0xFF1C1C1C)
    public static let roomKitBgSurface2 = roomKitDynamicColor(light: 0xFFEFEEEF, dark: 0xFF2A2A2A)
    public static let roomKitBgInset = roomKitDynamicColor(light: 0xFFF2F1F2, dark: 0xFF050505)
    public static let roomKitBgRaised = roomKitDynamicColor(light: 0xFFFFFFFF, dark: 0xFF333333)
    public static let roomKitBgAvatar = roomKitDynamicColor(light: 0xFFB4B3B4, dark: 0xFF3A3A3A)
    public static let roomKitBgCamera = roomKitDynamicColor(light: 0xFFE8E7E8, dark: 0xFF161616)
    public static let roomKitBgInverse = roomKitDynamicColor(light: 0xFF1C1B1C, dark: 0xFF000000)
    public static let roomKitBgGlass = roomKitDynamicColor(light: 0xD1FFFFFF, dark: 0xEB1C1C1C)
    public static let roomKitBgOverlay = roomKitDynamicColor(light: 0x52141314, dark: 0x94000000)
    public static let roomKitBgPopover = roomKitDynamicColor(light: 0xFAFFFFFF, dark: 0xF71C1C1C)
    public static let roomKitBgPopoverSolid = roomKitDynamicColor(light: 0xFCFFFFFF, dark: 0xFC1C1C1C)
    public static let roomKitBgHover = roomKitDynamicColor(light: 0x0F1C1B1C, dark: 0x0FF2F2F2)
    public static let roomKitBgHoverStrong = roomKitDynamicColor(light: 0x1A1C1B1C, dark: 0x1AF2F2F2)
    public static let roomKitBgPress = roomKitDynamicColor(light: 0x1F1C1B1C, dark: 0x1FF2F2F2)
    public static let roomKitBgOnMedia = UIColor(argbHex: 0x73000000)
    public static let roomKitBgOnMediaStrong = UIColor(argbHex: 0x9E000000)
    public static let roomKitBgHoverOnMedia = UIColor(argbHex: 0x29FFFFFF)
    public static let roomKitBgPressOnMedia = UIColor(argbHex: 0x3DFFFFFF)
    public static let roomKitBgVideo = roomKitDynamicColor(light: 0xFFE3E5E8, dark: 0xFF16181A)
    public static let roomKitBgControl = roomKitDynamicColor(light: 0xFFF4F5F9, dark: 0x0FF2F2F2)
    public static let roomKitMeetingBg = roomKitDynamicColor(light: 0xFFFFFFFF, dark: 0xFF0A0A0A)
    public static let roomKitShellBg = roomKitBgCanvas
    public static let roomKitSceneBg = roomKitBgCanvas

    public static let roomKitBorder = roomKitDynamicColor(light: 0x171C1B1C, dark: 0x1FF2F2F2)
    public static let roomKitBorderSubtle = roomKitDynamicColor(light: 0x0F1C1B1C, dark: 0x14F2F2F2)
    public static let roomKitBorderStrong = roomKitDynamicColor(light: 0x241C1B1C, dark: 0x2EF2F2F2)
    public static let roomKitBorderOnMedia = UIColor(argbHex: 0x1FFFFFFF)

    public static let roomKitAccent = UIColor(argbHex: 0xFF0071E3)
    public static let roomKitAccentSoft = UIColor(argbHex: 0x240071E3)
    public static let roomKitAccentSoftStrong = UIColor(argbHex: 0x380071E3)
    public static let roomKitAccentBorder = UIColor(argbHex: 0x470071E3)
    public static let roomKitAccentHover = UIColor(argbHex: 0xFF016BD6)
    public static let roomKitDanger = UIColor(argbHex: 0xFFFF453A)
    public static let roomKitDangerStrong = UIColor(argbHex: 0xFFFF3B30)
    public static let roomKitDangerHover = UIColor(argbHex: 0xFFF04237)
    public static let roomKitDangerSoft = UIColor(argbHex: 0x24FF453A)
    public static let roomKitDangerSoftStrong = UIColor(argbHex: 0x38FF453A)
    public static let roomKitFgOnDanger = UIColor(argbHex: 0xFFFFFFFF)
    public static let roomKitWarning = UIColor(argbHex: 0xFFFF9F0A)
    public static let roomKitSuccess = UIColor(argbHex: 0xFF34C759)
    public static let roomKitSuccessFg = UIColor(argbHex: 0xFFB8E6C8)

    public static let roomKitRoleAuth = UIColor(argbHex: 0xFFBA68C8)
    public static let roomKitRoleAuthSoft = UIColor(argbHex: 0x2EBA68C8)
    public static let roomKitRoleOwnerSoft = roomKitDynamicColor(light: 0xFFCCE3F9, dark: 0xFF162D44)
    public static let roomKitRoleOwnerSoftFg = roomKitDynamicColor(light: 0xFF0058B1, dark: 0xFF4D9CEB)
    public static let roomKitRoleAdminSoft = roomKitDynamicColor(light: 0xFFFFECCE, dark: 0xFF493618)
    public static let roomKitRoleAdminSoftFg = roomKitDynamicColor(light: 0xFF945C06, dark: 0xFFFF9F0A)
    public static let roomKitRoleSelfFg = roomKitFgSecondary
    public static let roomKitRoleSelfBg = roomKitDynamicColor(light: 0xFFE8E8E8, dark: 0xFF313131)

    public static let roomKitBubbleSelfBg = roomKitDynamicColor(light: 0xFFE0EEFC, dark: 0xFF0071E3)
    public static let roomKitBubbleSelfFg = roomKitDynamicColor(light: 0xFF1C1B1C, dark: 0xFFFFFFFF)
    public static let roomKitBubbleOtherBg = roomKitDynamicColor(light: 0xFFF6F6F6, dark: 0x1AF2F2F2)
    public static let roomKitBubbleOtherFg = roomKitFgPrimary

    public static let roomKitTileChipBg = UIColor(argbHex: 0x9E707074)
    public static let roomKitTileChipBgHover = UIColor(argbHex: 0xC7848488)
    public static let roomKitFocusRing = UIColor(argbHex: 0x8C0071E3)
    public static let roomKitFocusRingDanger = UIColor(argbHex: 0x8CFF453A)
    public static let roomKitToggleOff = roomKitDynamicColor(light: 0xFFE5E5EA, dark: 0xFF9A9AA0)
    public static let roomKitToggleOffHover = roomKitDynamicColor(light: 0xFFD8D8DC, dark: 0xFF9A9AA0)
    public static let roomKitControlKnob = UIColor(argbHex: 0xFFFFFFFF)
    public static let roomKitToggleKnobShadow = UIColor(argbHex: 0x38000000)
    public static let roomKitToggleKnobShadowSm = UIColor(argbHex: 0x40000000)
    public static let roomKitScrollbarThumb = roomKitDynamicColor(light: 0x381C1B1C, dark: 0x38F2F2F2)
    public static let roomKitIcoSlash = roomKitDynamicColor(light: 0xFFE0362B, dark: 0xFFFF453A)

    public static let roomKitLockFill = roomKitDynamicColor(light: 0x14767C86, dark: 0x1AA0A6B0)
    public static let roomKitLockBorder = roomKitDynamicColor(light: 0x6B767C86, dark: 0x66A0A6B0)
    public static let roomKitLockChip = roomKitDynamicColor(light: 0x24767C86, dark: 0x29A0A6B0)
    public static let roomKitLockBadgeBg = roomKitDynamicColor(light: 0x2E767C86, dark: 0x33A0A6B0)
    public static let roomKitLockBadgeBorder = roomKitDynamicColor(light: 0x4D767C86, dark: 0x4DA0A6B0)
    public static let roomKitLockTitle = roomKitDynamicColor(light: 0xFF72777F, dark: 0xFFA8ADB5)
    public static let roomKitLockSub = roomKitDynamicColor(light: 0xFF979CA4, dark: 0xFF848A93)

    public static let roomKitShadowColor = UIColor(argbHex: 0xFF000000)
    public static let roomKitShadowMd = roomKitDynamicColor(light: 0x14000000, dark: 0x66000000)
    public static let roomKitShadowLg = roomKitDynamicColor(light: 0x1F000000, dark: 0x8C000000)
    public static let roomKitToastBg = UIColor(argbHex: 0xBF000000)
    public static let roomKitDangerFaint = UIColor(argbHex: 0x14FF453A)
    public static let roomKitAccentSoftTint = UIColor(argbHex: 0xFF3890E9)
    public static let roomKitSeparator = roomKitDynamicColor(light: 0x381C1B1C, dark: 0x38F2F2F2)
    public static let roomKitInfoLine = roomKitDynamicColor(light: 0x0F1C1B1C, dark: 0x0FF2F2F2)
    public static let roomKitCopySuccessFg = roomKitDynamicColor(light: 0xFF2FA54D, dark: 0xFF5AD078)
    public static let roomKitCopySuccessBg = UIColor(argbHex: 0x1F34C759)
    public static let roomKitRoomInfoCopiedBg = UIColor(argbHex: 0x2434C759)
    public static let roomKitSuccessBorder = UIColor(argbHex: 0xD934C759)
    public static let roomKitBgPageIndicator = UIColor(argbHex: 0x6B000000)
    public static let roomKitBgSharePlaceholder = roomKitDynamicColor(light: 0xFFF4F4F4, dark: 0xFF000000)
    public static let roomKitCaptionOverlayBg = UIColor(argbHex: 0x94101218)
    public static let roomKitCaptionOverlayBorder = roomKitBorderOnMedia
    public static let roomKitCaptionOverlayShadow = UIColor(argbHex: 0x38000000)
    public static let roomKitTranscriptJumpShadow = roomKitDynamicColor(light: 0x2E1C1B1C, dark: 0x2E000000)
    public static let roomKitCaptionName = UIColor(argbHex: 0xEBFFFFFF)
    public static let roomKitCaptionTranslation = UIColor(argbHex: 0x9EFFFFFF)
    public static let roomKitCaptionTranscribing = UIColor(argbHex: 0x80FFFFFF)
}

extension UIColor {

    public convenience init(argbHex: UInt32) {
        self.init(
            red: CGFloat((argbHex >> 16) & 0xFF) / 255.0,
            green: CGFloat((argbHex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(argbHex & 0xFF) / 255.0,
            alpha: CGFloat((argbHex >> 24) & 0xFF) / 255.0
        )
    }
}

extension UIImage {

    public static func solid(_ color: UIColor) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1))
        return renderer.image { color.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 1, height: 1)) }
    }
}
