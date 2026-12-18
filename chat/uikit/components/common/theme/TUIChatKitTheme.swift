import Foundation
import UIKit

public enum TUIChatKitTheme {

    public static var colors: TUIChatKitColorScheme {
        return TUIChatKitColorScheme()
    }

    public static var fonts: SemanticFontScheme {
        return FontScheme
    }

    public static var metrics: SemanticMetricsScheme {
        return MetricsScheme
    }

    public static var spacing: SemanticSpacingScheme { SpacingScheme }

    public static var radius: SemanticRadiusScheme { RadiusScheme }
}

public struct TUIChatKitColorScheme {
    public var bgColorOperate: UIColor { dynamic(\.bgColorOperate) }

    public var bgColorInput: UIColor { dynamic(\.bgColorInput) }

    public var bgColorTopBar: UIColor { dynamic(\.bgColorTopBar) }

    public var bgColorDefault: UIColor { dynamic(\.bgColorDefault) }

    public var bgColorEntryCard: UIColor { dynamic(\.bgColorEntryCard) }

    public var bgColorBottomBar: UIColor { dynamic(\.bgColorBottomBar) }

    public var bgColorBubbleOwn: UIColor { dynamic(\.bgColorBubbleOwn) }

    public var bgColorBubbleReciprocal: UIColor { dynamic(\.bgColorBubbleReciprocal) }

    public var bgColorAvatar: UIColor { dynamic(\.bgColorAvatar) }

    public var bgColorDialog: UIColor { dynamic(\.bgColorDialog) }

    public var bgColorMask: UIColor { dynamic(\.bgColorMask) }

    public var textColorPrimary: UIColor { dynamic(\.textColorPrimary) }

    public var textColorSecondary: UIColor { dynamic(\.textColorSecondary) }

    public var textColorTertiary: UIColor { dynamic(\.textColorTertiary) }

    public var textColorAntiPrimary: UIColor { dynamic(\.textColorAntiPrimary) }

    public var textColorAntiSecondary: UIColor { dynamic(\.textColorAntiSecondary) }

    public var textColorLink: UIColor { dynamic(\.textColorLink) }

    public var textColorButton: UIColor { dynamic(\.textColorButton) }

    public var textColorError: UIColor { dynamic(\.textColorError) }

    public var textColorDisable: UIColor { dynamic(\.textColorDisable) }

    public var textColorLinkDisabled: UIColor { dynamic(\.textColorLinkDisabled) }

    public var textColorButtonDisabled: UIColor { dynamic(\.textColorButtonDisabled) }

    public var textColorSuccess: UIColor { dynamic(\.textColorSuccess) }

    public var textColorWarning: UIColor { dynamic(\.textColorWarning) }

    public var shadowColor: UIColor { dynamic(\.shadowColor) }

    public var floatingColorDefault: UIColor { dynamic(\.floatingColorDefault) }

    public var dropdownColorDefault: UIColor { dynamic(\.dropdownColorDefault) }

    public var dropdownColorHover: UIColor { dynamic(\.dropdownColorHover) }

    public var buttonColorPrimaryDefault: UIColor { dynamic(\.buttonColorPrimaryDefault) }

    public var buttonColorPrimaryDisabled: UIColor { dynamic(\.buttonColorPrimaryDisabled) }

    public var buttonColorSecondaryDefault: UIColor { dynamic(\.buttonColorSecondaryDefault) }

    public var buttonColorHangupDefault: UIColor { dynamic(\.buttonColorHangupDefault) }

    public var buttonColorOff: UIColor { dynamic(\.buttonColorOff) }

    public var strokeColorPrimary: UIColor { dynamic(\.strokeColorPrimary) }

    public var strokeColorSecondary: UIColor { dynamic(\.strokeColorSecondary) }

    public var strokeColorModule: UIColor { dynamic(\.strokeColorModule) }

    public var scrollbarColorDefault: UIColor { dynamic(\.scrollbarColorDefault) }

    public var listColorDefault: UIColor { dynamic(\.listColorDefault) }

    public var switchColorOn: UIColor { dynamic(\.switchColorOn) }

    public var bgColorDialogModule: UIColor { dynamic(\.bgColorDialogModule) }

    public var bgColorFunction: UIColor { dynamic(\.bgColorFunction) }

    public var bgColorTagMask: UIColor { dynamic(\.bgColorTagMask) }

    public var bgColorElementMask: UIColor { dynamic(\.bgColorElementMask) }

    public var bgColorEmojiPanel: UIColor { dynamic(\.bgColorEmojiPanel) }

    public var textColorSummary: UIColor { dynamic(\.textColorSummary) }

    public var textColorFloating: UIColor { dynamic(\.textColorFloating) }

    public var listColorHover: UIColor { dynamic(\.listColorHover) }

    public var listColorFocused: UIColor { dynamic(\.listColorFocused) }

    public var buttonColorPrimaryActive: UIColor { dynamic(\.buttonColorPrimaryActive) }

    public var buttonColorSecondaryActive: UIColor { dynamic(\.buttonColorSecondaryActive) }

    public var buttonColorAccept: UIColor { dynamic(\.buttonColorAccept) }

    public var floatingColorOperate: UIColor { dynamic(\.floatingColorOperate) }

    public var dropdownColorActive: UIColor { dynamic(\.dropdownColorActive) }

    public var checkboxColorSelected: UIColor { dynamic(\.checkboxColorSelected) }

    public var switchColorOff: UIColor { dynamic(\.switchColorOff) }

    public var tabColorSelected: UIColor { dynamic(\.tabColorSelected) }

    public var tabColorUnselected: UIColor { dynamic(\.tabColorUnselected) }

    public var toastColorDefault: UIColor { dynamic(\.toastColorDefault) }

    public var tagColorLevel1: UIColor { dynamic(\.tagColorLevel1) }

    public var tagColorLevel2: UIColor { dynamic(\.tagColorLevel2) }

    public var tagColorLevel3: UIColor { dynamic(\.tagColorLevel3) }

    public var tagColorLevel4: UIColor { dynamic(\.tagColorLevel4) }

    public var clearColor: UIColor { dynamic(\.clearColor) }

    public init() {}

    private func dynamic(_ keyPath: KeyPath<SemanticColorScheme, UIColor>) -> UIColor {
        return UIColor { traits in
            ThemeState.shared.colors(resolvingWith: traits)[keyPath: keyPath]
        }
    }
}