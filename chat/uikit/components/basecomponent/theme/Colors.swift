import Foundation
import UIKit

// WeChat Light / Dark values from the Chat redesign token table. With a custom primary color, ThemeState
// derives only brand tokens and the own bubble from it (see getCustomScheme); neutrals keep these values.
let LightSemanticScheme = SemanticColorScheme(
    textColorPrimary: UIColor(hexValue: 0xFF191919),
    textColorSecondary: UIColor(hexValue: 0xFF707070),
    textColorTertiary: UIColor(hexValue: 0xFFB2B2B2),
    textColorDisable: UIColor(hexValue: 0xFFBEBEBE),
    textColorButton: UIColor(hexValue: 0xFFFFFFFF),
    textColorButtonDisabled: UIColor(hexValue: 0xE6FFFFFF),
    textColorLink: UIColor(hexValue: 0xFF576B95),
    textColorLinkHover: UIColor(hexValue: 0xFF6B7FA8),
    textColorLinkActive: UIColor(hexValue: 0xFF46597F),
    textColorLinkDisabled: UIColor(hexValue: 0xFFB5BDD0),
    textColorAntiPrimary: UIColor(hexValue: 0xFF191919),
    textColorAntiSecondary: UIColor(hexValue: 0x8C000000),
    textColorWarning: UIColor(hexValue: 0xFFFA9D3B),
    textColorSuccess: UIColor(hexValue: 0xFF06AD56),
    textColorError: UIColor(hexValue: 0xFFFA5151),
    bgColorTopBar: UIColor(hexValue: 0xFFEDEDED),
    bgColorOperate: UIColor(hexValue: 0xFFFFFFFF),
    bgColorDialog: UIColor(hexValue: 0xFFFFFFFF),
    bgColorDialogModule: UIColor(hexValue: 0xFFF7F7F7),
    bgColorEntryCard: UIColor(hexValue: 0xFFF7F7F7),
    bgColorFunction: UIColor(hexValue: 0xFFFFFFFF),
    bgColorBottomBar: UIColor(hexValue: 0xFFF6F6F6),
    bgColorInput: UIColor(hexValue: 0xFFFFFFFF),
    bgColorBubbleReciprocal: UIColor(hexValue: 0xFFFFFFFF),
    bgColorBubbleOwn: UIColor(hexValue: 0xFF97EC68),
    bgColorDefault: UIColor(hexValue: 0xFFEDEDED),
    bgColorTagMask: UIColor(hexValue: 0x0D000000),
    bgColorElementMask: UIColor(hexValue: 0x66000000),
    bgColorMask: UIColor(hexValue: 0x80000000),
    bgColorMaskDisappeared: UIColor(hexValue: 0x00FFFFFF),
    bgColorMaskBegin: UIColor(hexValue: 0xFFFFFFFF),
    bgColorAvatar: UIColor(hexValue: 0xFFDDDEE0),
    strokeColorPrimary: UIColor(hexValue: 0x1A000000),
    strokeColorSecondary: UIColor(hexValue: 0x14000000),
    strokeColorModule: UIColor(hexValue: 0x1F000000),
    shadowColor: UIColor(hexValue: 0x1F000000),
    listColorDefault: UIColor(hexValue: 0xFFFFFFFF),
    listColorHover: UIColor(hexValue: 0xFFE6E6E6),
    listColorFocused: UIColor(hexValue: 0xFFEFEFEF),
    buttonColorPrimaryDefault: UIColor(hexValue: 0xFF07C160),
    buttonColorPrimaryHover: UIColor(hexValue: 0xFF06AE56),
    buttonColorPrimaryActive: UIColor(hexValue: 0xFF059B4C),
    buttonColorPrimaryDisabled: UIColor(hexValue: 0xFF9DE0BB),
    buttonColorSecondaryDefault: UIColor(hexValue: 0xFFF2F2F2),
    buttonColorSecondaryHover: UIColor(hexValue: 0xFFEAEAEA),
    buttonColorSecondaryActive: UIColor(hexValue: 0xFFE0E0E0),
    buttonColorSecondaryDisabled: UIColor(hexValue: 0xFFF7F7F7),
    buttonColorAccept: UIColor(hexValue: 0xFF07C160),
    buttonColorHangupDefault: UIColor(hexValue: 0xFFFA5151),
    buttonColorHangupDisabled: UIColor(hexValue: 0xFFFDB9B9),
    buttonColorHangupHover: UIColor(hexValue: 0xFFF43E3E),
    buttonColorHangupActive: UIColor(hexValue: 0xFFE03535),
    buttonColorOn: UIColor(hexValue: 0xFFFFFFFF),
    buttonColorOff: UIColor(hexValue: 0x66000000),
    dropdownColorDefault: UIColor(hexValue: 0xFFFFFFFF),
    dropdownColorHover: UIColor(hexValue: 0xFFF2F2F2),
    dropdownColorActive: UIColor(hexValue: 0xFFE6E6E6),
    scrollbarColorDefault: UIColor(hexValue: 0x1F000000),
    scrollbarColorHover: UIColor(hexValue: 0x40000000),
    floatingColorDefault: UIColor(hexValue: 0xFF4C4C4C),
    floatingColorOperate: UIColor(hexValue: 0xFF5E5E5E),
    checkboxColorSelected: UIColor(hexValue: 0xFF07C160),
    toastColorWarning: UIColor(hexValue: 0xFFFA9D3B),
    toastColorSuccess: UIColor(hexValue: 0xFF07C160),
    toastColorError: UIColor(hexValue: 0xFFFA5151),
    toastColorDefault: UIColor(hexValue: 0xB3111111),
    tagColorLevel1: UIColor(hexValue: 0xFF2782D7),
    tagColorLevel2: UIColor(hexValue: 0xFFFA9D3B),
    tagColorLevel3: UIColor(hexValue: 0xFF9270CA),
    tagColorLevel4: UIColor(hexValue: 0xFF576B95),
    switchColorOff: UIColor(hexValue: 0xFFC5C5C7),
    switchColorOn: UIColor(hexValue: 0xFF07C160),
    switchColorButton: UIColor(hexValue: 0xFFFFFFFF),
    sliderColorFilled: UIColor(hexValue: 0xFF07C160),
    sliderColorEmpty: UIColor(hexValue: 0xFFE5E5E5),
    sliderColorButton: UIColor(hexValue: 0xFFFFFFFF),
    tabColorSelected: UIColor(hexValue: 0xFF07C160),
    tabColorUnselected: UIColor(hexValue: 0xFF191919),
    tabColorOption: UIColor(hexValue: 0xFFF7F7F7),
    textColorSummary: UIColor(hexValue: 0xFFA3A3A3),
    textColorFloating: UIColor(hexValue: 0xFFFFFFFF),
    bgColorEmojiPanel: UIColor(hexValue: 0xFFECECEC),
    clearColor: Colors.Transparent
)
let DarkSemanticScheme = SemanticColorScheme(
    textColorPrimary: UIColor(hexValue: 0xFFD5D5D5),
    textColorSecondary: UIColor(hexValue: 0xFF8F8F8F),
    textColorTertiary: UIColor(hexValue: 0xFF5F5F5F),
    textColorDisable: UIColor(hexValue: 0xFF393939),
    textColorButton: UIColor(hexValue: 0xFFFFFFFF),
    textColorButtonDisabled: UIColor(hexValue: 0x66FFFFFF),
    textColorLink: UIColor(hexValue: 0xFF7D90A9),
    textColorLinkHover: UIColor(hexValue: 0xFF93A4BA),
    textColorLinkActive: UIColor(hexValue: 0xFF6A7D96),
    textColorLinkDisabled: UIColor(hexValue: 0xFF3F4855),
    textColorAntiPrimary: UIColor(hexValue: 0xE6000000),
    textColorAntiSecondary: UIColor(hexValue: 0x8C000000),
    textColorWarning: UIColor(hexValue: 0xFFC87D2F),
    textColorSuccess: UIColor(hexValue: 0xFF06AD56),
    textColorError: UIColor(hexValue: 0xFFFA5151),
    bgColorTopBar: UIColor(hexValue: 0xFF111111),
    bgColorOperate: UIColor(hexValue: 0xFF191919),
    bgColorDialog: UIColor(hexValue: 0xFF191919),
    bgColorDialogModule: UIColor(hexValue: 0xFF1F1F1F),
    bgColorEntryCard: UIColor(hexValue: 0xFF1F1F1F),
    bgColorFunction: UIColor(hexValue: 0xFF191919),
    bgColorBottomBar: UIColor(hexValue: 0xFF1D1D1D),
    bgColorInput: UIColor(hexValue: 0xFF191919),
    bgColorBubbleReciprocal: UIColor(hexValue: 0xFF2C2C2C),
    bgColorBubbleOwn: UIColor(hexValue: 0xFF2CB562),
    bgColorDefault: UIColor(hexValue: 0xFF111111),
    bgColorTagMask: UIColor(hexValue: 0x14FFFFFF),
    bgColorElementMask: UIColor(hexValue: 0x66000000),
    bgColorMask: UIColor(hexValue: 0x80000000),
    bgColorMaskDisappeared: UIColor(hexValue: 0x00111111),
    bgColorMaskBegin: UIColor(hexValue: 0xFF111111),
    bgColorAvatar: UIColor(hexValue: 0xFF2C2C2C),
    strokeColorPrimary: UIColor(hexValue: 0x14FFFFFF),
    strokeColorSecondary: UIColor(hexValue: 0x0FFFFFFF),
    strokeColorModule: UIColor(hexValue: 0x26FFFFFF),
    shadowColor: UIColor(hexValue: 0x1F000000),
    listColorDefault: UIColor(hexValue: 0xFF191919),
    listColorHover: UIColor(hexValue: 0xFF3A3A3A),
    listColorFocused: UIColor(hexValue: 0xFF202020),
    buttonColorPrimaryDefault: UIColor(hexValue: 0xFF07C160),
    buttonColorPrimaryHover: UIColor(hexValue: 0xFF06AE56),
    buttonColorPrimaryActive: UIColor(hexValue: 0xFF059B4C),
    buttonColorPrimaryDisabled: UIColor(hexValue: 0xFF1D5E3C),
    buttonColorSecondaryDefault: UIColor(hexValue: 0xFF2C2C2C),
    buttonColorSecondaryHover: UIColor(hexValue: 0xFF333333),
    buttonColorSecondaryActive: UIColor(hexValue: 0xFF3A3A3A),
    buttonColorSecondaryDisabled: UIColor(hexValue: 0xFF1F1F1F),
    buttonColorAccept: UIColor(hexValue: 0xFF07C160),
    buttonColorHangupDefault: UIColor(hexValue: 0xFFFA5151),
    buttonColorHangupDisabled: UIColor(hexValue: 0xFF6B2A2A),
    buttonColorHangupHover: UIColor(hexValue: 0xFFF43E3E),
    buttonColorHangupActive: UIColor(hexValue: 0xFFE03535),
    buttonColorOn: UIColor(hexValue: 0xFFFFFFFF),
    buttonColorOff: UIColor(hexValue: 0x66FFFFFF),
    dropdownColorDefault: UIColor(hexValue: 0xFF191919),
    dropdownColorHover: UIColor(hexValue: 0xFF2C2C2C),
    dropdownColorActive: UIColor(hexValue: 0xFF3A3A3A),
    scrollbarColorDefault: UIColor(hexValue: 0x24FFFFFF),
    scrollbarColorHover: UIColor(hexValue: 0x40FFFFFF),
    floatingColorDefault: UIColor(hexValue: 0xFF404040),
    floatingColorOperate: UIColor(hexValue: 0xFF4C4C4C),
    checkboxColorSelected: UIColor(hexValue: 0xFF07C160),
    toastColorWarning: UIColor(hexValue: 0xFFFA9D3B),
    toastColorSuccess: UIColor(hexValue: 0xFF07C160),
    toastColorError: UIColor(hexValue: 0xFFFA5151),
    toastColorDefault: UIColor(hexValue: 0xB3111111),
    tagColorLevel1: UIColor(hexValue: 0xFF2782D7),
    tagColorLevel2: UIColor(hexValue: 0xFFFA9D3B),
    tagColorLevel3: UIColor(hexValue: 0xFF9270CA),
    tagColorLevel4: UIColor(hexValue: 0xFF7D90A9),
    switchColorOff: UIColor(hexValue: 0xFF58585A),
    switchColorOn: UIColor(hexValue: 0xFF07C160),
    switchColorButton: UIColor(hexValue: 0xFFFFFFFF),
    sliderColorFilled: UIColor(hexValue: 0xFF07C160),
    sliderColorEmpty: UIColor(hexValue: 0xFF3A3A3A),
    sliderColorButton: UIColor(hexValue: 0xFFFFFFFF),
    tabColorSelected: UIColor(hexValue: 0xFF07C160),
    tabColorUnselected: UIColor(hexValue: 0xFFD5D5D5),
    tabColorOption: UIColor(hexValue: 0xFF1F1F1F),
    textColorSummary: UIColor(hexValue: 0xFF626262),
    textColorFloating: UIColor(hexValue: 0xFFDADADA),
    bgColorEmojiPanel: UIColor(hexValue: 0xFF171717),
    clearColor: Colors.Transparent
)
public struct SemanticColorScheme {
    public let textColorPrimary: UIColor

    public let textColorSecondary: UIColor

    public let textColorTertiary: UIColor

    public let textColorDisable: UIColor

    public let textColorButton: UIColor

    public let textColorButtonDisabled: UIColor

    public let textColorLink: UIColor

    public let textColorLinkHover: UIColor

    public let textColorLinkActive: UIColor

    public let textColorLinkDisabled: UIColor

    public let textColorAntiPrimary: UIColor

    public let textColorAntiSecondary: UIColor

    public let textColorWarning: UIColor

    public let textColorSuccess: UIColor

    public let textColorError: UIColor

    public let bgColorTopBar: UIColor

    public let bgColorOperate: UIColor

    public let bgColorDialog: UIColor

    public let bgColorDialogModule: UIColor

    public let bgColorEntryCard: UIColor

    public let bgColorFunction: UIColor

    public let bgColorBottomBar: UIColor

    public let bgColorInput: UIColor

    public let bgColorBubbleReciprocal: UIColor

    public let bgColorBubbleOwn: UIColor

    public let bgColorDefault: UIColor

    public let bgColorTagMask: UIColor

    public let bgColorElementMask: UIColor

    public let bgColorMask: UIColor

    public let bgColorMaskDisappeared: UIColor

    public let bgColorMaskBegin: UIColor

    public let bgColorAvatar: UIColor

    public let strokeColorPrimary: UIColor

    public let strokeColorSecondary: UIColor

    public let strokeColorModule: UIColor

    public let shadowColor: UIColor

    public let listColorDefault: UIColor

    public let listColorHover: UIColor

    public let listColorFocused: UIColor

    public let buttonColorPrimaryDefault: UIColor

    public let buttonColorPrimaryHover: UIColor

    public let buttonColorPrimaryActive: UIColor

    public let buttonColorPrimaryDisabled: UIColor

    public let buttonColorSecondaryDefault: UIColor

    public let buttonColorSecondaryHover: UIColor

    public let buttonColorSecondaryActive: UIColor

    public let buttonColorSecondaryDisabled: UIColor

    public let buttonColorAccept: UIColor

    public let buttonColorHangupDefault: UIColor

    public let buttonColorHangupDisabled: UIColor

    public let buttonColorHangupHover: UIColor

    public let buttonColorHangupActive: UIColor

    public let buttonColorOn: UIColor

    public let buttonColorOff: UIColor

    public let dropdownColorDefault: UIColor

    public let dropdownColorHover: UIColor

    public let dropdownColorActive: UIColor

    public let scrollbarColorDefault: UIColor

    public let scrollbarColorHover: UIColor

    public let floatingColorDefault: UIColor

    public let floatingColorOperate: UIColor

    public let checkboxColorSelected: UIColor

    public let toastColorWarning: UIColor

    public let toastColorSuccess: UIColor

    public let toastColorError: UIColor

    public let toastColorDefault: UIColor

    public let tagColorLevel1: UIColor

    public let tagColorLevel2: UIColor

    public let tagColorLevel3: UIColor

    public let tagColorLevel4: UIColor

    public let switchColorOff: UIColor

    public let switchColorOn: UIColor

    public let switchColorButton: UIColor

    public let sliderColorFilled: UIColor

    public let sliderColorEmpty: UIColor

    public let sliderColorButton: UIColor

    public let tabColorSelected: UIColor

    public let tabColorUnselected: UIColor

    public let tabColorOption: UIColor

    public let textColorSummary: UIColor

    public let textColorFloating: UIColor

    public let bgColorEmojiPanel: UIColor

    public let clearColor: UIColor
}

// MARK: - Colors

enum Colors {

    static let Black1 = UIColor(hexValue: 0xFF000000)
    static let Black2 = UIColor(hexValue: 0xE6000000)
    static let Black3 = UIColor(hexValue: 0xB8000000)
    static let Black4 = UIColor(hexValue: 0x8C000000)
    static let Black5 = UIColor(hexValue: 0x66000000)
    static let Black6 = UIColor(hexValue: 0x40000000)
    static let Black7 = UIColor(hexValue: 0x1F000000)
    static let Black8 = UIColor(hexValue: 0x0F000000)

    static let White1 = UIColor(hexValue: 0xFFFFFFFF)
    static let White2 = UIColor(hexValue: 0xEDFFFFFF)
    static let White3 = UIColor(hexValue: 0xBFFFFFFF)
    static let White4 = UIColor(hexValue: 0x8CFFFFFF)
    static let White5 = UIColor(hexValue: 0x6BFFFFFF)
    static let White6 = UIColor(hexValue: 0x4DFFFFFF)
    static let White7 = UIColor(hexValue: 0x24FFFFFF)

    static let GrayLight1 = UIColor(hexValue: 0xFFF7F7F7)
    static let GrayLight2 = UIColor(hexValue: 0xFFEDEDED)
    static let GrayLight3 = UIColor(hexValue: 0xFFE5E5E5)
    static let GrayLight4 = UIColor(hexValue: 0xFFD1D1D1)
    static let GrayLight5 = UIColor(hexValue: 0xFFC0C0C0)
    static let GrayLight6 = UIColor(hexValue: 0xFFB2B2B2)
    static let GrayLight7 = UIColor(hexValue: 0xFFA3A3A3)

    static let GrayDark1 = UIColor(hexValue: 0xFF111111)
    static let GrayDark2 = UIColor(hexValue: 0xFF191919)
    static let GrayDark3 = UIColor(hexValue: 0xFF2C2C2C)
    static let GrayDark4 = UIColor(hexValue: 0xFF3A3A3A)
    static let GrayDark5 = UIColor(hexValue: 0xFF4C4C4C)
    static let GrayDark6 = UIColor(hexValue: 0xFF5F5F5F)
    static let GrayDark7 = UIColor(hexValue: 0xFF707070)

    static let ThemeLight1 = UIColor(hexValue: 0xFFEBF3FF)
    static let ThemeLight2 = UIColor(hexValue: 0xFFCCE2FF)
    static let ThemeLight3 = UIColor(hexValue: 0xFFADCFFF)
    static let ThemeLight4 = UIColor(hexValue: 0xFF7AAFFF)
    static let ThemeLight5 = UIColor(hexValue: 0xFF4588F5)
    static let ThemeLight6 = UIColor(hexValue: 0xFF1C66E5)
    static let ThemeLight7 = UIColor(hexValue: 0xFF0D49BF)
    static let ThemeLight8 = UIColor(hexValue: 0xFF033099)
    static let ThemeLight9 = UIColor(hexValue: 0xFF001F73)
    static let ThemeLight10 = UIColor(hexValue: 0xFF00124D)

    static let ThemeDark1 = UIColor(hexValue: 0xFF1C2333)
    static let ThemeDark2 = UIColor(hexValue: 0xFF243047)
    static let ThemeDark3 = UIColor(hexValue: 0xFF2F4875)
    static let ThemeDark4 = UIColor(hexValue: 0xFF305BA6)
    static let ThemeDark5 = UIColor(hexValue: 0xFF2B6AD6)
    static let ThemeDark6 = UIColor(hexValue: 0xFF4086FF)
    static let ThemeDark7 = UIColor(hexValue: 0xFF5C9DFF)
    static let ThemeDark8 = UIColor(hexValue: 0xFF78B0FF)
    static let ThemeDark9 = UIColor(hexValue: 0xFF9CC7FF)
    static let ThemeDark10 = UIColor(hexValue: 0xFFC2DEFF)

    static let GreenLight1 = UIColor(hexValue: 0xFFE1F7EB)
    static let GreenLight2 = UIColor(hexValue: 0xFFB6F0D1)
    static let GreenLight3 = UIColor(hexValue: 0xFF84E3B5)
    static let GreenLight4 = UIColor(hexValue: 0xFF5AD69E)
    static let GreenLight5 = UIColor(hexValue: 0xFF3CC98C)
    static let GreenLight6 = UIColor(hexValue: 0xFF0ABF77)
    static let GreenLight7 = UIColor(hexValue: 0xFF09A768)
    static let GreenLight8 = UIColor(hexValue: 0xFF078F59)
    static let GreenLight9 = UIColor(hexValue: 0xFF067049)
    static let GreenLight10 = UIColor(hexValue: 0xFF044D37)

    static let GreenDark1 = UIColor(hexValue: 0xFF1A2620)
    static let GreenDark2 = UIColor(hexValue: 0xFF22352C)
    static let GreenDark3 = UIColor(hexValue: 0xFF2F4F3F)
    static let GreenDark4 = UIColor(hexValue: 0xFF377355)
    static let GreenDark5 = UIColor(hexValue: 0xFF368F65)
    static let GreenDark6 = UIColor(hexValue: 0xFF38A673)
    static let GreenDark7 = UIColor(hexValue: 0xFF62B58B)
    static let GreenDark8 = UIColor(hexValue: 0xFF8BC7A9)
    static let GreenDark9 = UIColor(hexValue: 0xFFA9D4BD)
    static let GreenDark10 = UIColor(hexValue: 0xFFC8E5D5)

    static let RedLight1 = UIColor(hexValue: 0xFFFFE7E6)
    static let RedLight2 = UIColor(hexValue: 0xFFFCC9C7)
    static let RedLight3 = UIColor(hexValue: 0xFFFAAEAC)
    static let RedLight4 = UIColor(hexValue: 0xFFF58989)
    static let RedLight5 = UIColor(hexValue: 0xFFE86666)
    static let RedLight6 = UIColor(hexValue: 0xFFE54545)
    static let RedLight7 = UIColor(hexValue: 0xFFC93439)
    static let RedLight8 = UIColor(hexValue: 0xFFAD2934)
    static let RedLight9 = UIColor(hexValue: 0xFF8F222D)
    static let RedLight10 = UIColor(hexValue: 0xFF6B1A27)

    static let RedDark1 = UIColor(hexValue: 0xFF2B1C1F)
    static let RedDark2 = UIColor(hexValue: 0xFF422324)
    static let RedDark3 = UIColor(hexValue: 0xFF613234)
    static let RedDark4 = UIColor(hexValue: 0xFF8A4242)
    static let RedDark5 = UIColor(hexValue: 0xFFC2544E)
    static let RedDark6 = UIColor(hexValue: 0xFFE6594C)
    static let RedDark7 = UIColor(hexValue: 0xFFE57A6E)
    static let RedDark8 = UIColor(hexValue: 0xFFF3A599)
    static let RedDark9 = UIColor(hexValue: 0xFFFACBC3)
    static let RedDark10 = UIColor(hexValue: 0xFFFAE4DE)

    static let OrangeLight1 = UIColor(hexValue: 0xFFFFEEDB)
    static let OrangeLight2 = UIColor(hexValue: 0xFFFFD6B2)
    static let OrangeLight3 = UIColor(hexValue: 0xFFFFBE85)
    static let OrangeLight4 = UIColor(hexValue: 0xFFFFA455)
    static let OrangeLight5 = UIColor(hexValue: 0xFFFF8B2B)
    static let OrangeLight6 = UIColor(hexValue: 0xFFFF7200)
    static let OrangeLight7 = UIColor(hexValue: 0xFFE05D00)
    static let OrangeLight8 = UIColor(hexValue: 0xFFBF4900)
    static let OrangeLight9 = UIColor(hexValue: 0xFF8F370B)
    static let OrangeLight10 = UIColor(hexValue: 0xFF662200)

    static let OrangeDark1 = UIColor(hexValue: 0xFF211A19)
    static let OrangeDark2 = UIColor(hexValue: 0xFF35231A)
    static let OrangeDark3 = UIColor(hexValue: 0xFF462E1F)
    static let OrangeDark4 = UIColor(hexValue: 0xFF653C21)
    static let OrangeDark5 = UIColor(hexValue: 0xFF96562A)
    static let OrangeDark6 = UIColor(hexValue: 0xFFE37F32)
    static let OrangeDark7 = UIColor(hexValue: 0xFFE39552)
    static let OrangeDark8 = UIColor(hexValue: 0xFFEEAD72)
    static let OrangeDark9 = UIColor(hexValue: 0xFFF7CFA4)
    static let OrangeDark10 = UIColor(hexValue: 0xFFF9E9D1)

    static let Transparent = UIColor.clear

    static let AccentTurquoiseLight = UIColor(hexValue: 0xFF00ABD6)
    static let AccentPurpleLight = UIColor(hexValue: 0xFF8157FF)
    static let AccentMagentaLight = UIColor(hexValue: 0xFFF5457F)
    static let AccentOrangeLight = UIColor(hexValue: 0xFFFF6A4C)

    static let AccentTurquoiseDark = UIColor(hexValue: 0xFF008FB2)
    static let AccentPurpleDark = UIColor(hexValue: 0xFF693CF0)
    static let AccentMagentaDark = UIColor(hexValue: 0xFFC22F56)
    static let AccentOrangeDark = UIColor(hexValue: 0xFFF25B35)
}