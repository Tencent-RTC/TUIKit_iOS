import Foundation
import UIKit

let FontScheme = SemanticFontScheme(
    title1Bold: Fonts.Bold40,
    title2Bold: Fonts.Bold36,
    title3Bold: Fonts.Bold34,
    title4Bold: Fonts.Bold32,
    body1Bold: Fonts.Bold28,
    body2Bold: Fonts.Bold24,
    body3Bold: Fonts.Bold20,
    body4Bold: Fonts.Bold18,
    caption1Bold: Fonts.Bold16,
    caption2Bold: Fonts.Bold14,
    caption3Bold: Fonts.Bold12,
    caption4Bold: Fonts.Bold10,
    title1Medium: Fonts.Medium40,
    title2Medium: Fonts.Medium36,
    title3Medium: Fonts.Medium34,
    title4Medium: Fonts.Medium32,
    body1Medium: Fonts.Medium28,
    body2Medium: Fonts.Medium24,
    body3Medium: Fonts.Medium20,
    body4Medium: Fonts.Medium18,
    caption1Medium: Fonts.Medium16,
    caption2Medium: Fonts.Medium14,
    caption3Medium: Fonts.Medium12,
    caption4Medium: Fonts.Medium10,
    title1Regular: Fonts.Regular40,
    title2Regular: Fonts.Regular36,
    title3Regular: Fonts.Regular34,
    title4Regular: Fonts.Regular32,
    body1Regular: Fonts.Regular28,
    body2Regular: Fonts.Regular24,
    body3Regular: Fonts.Regular20,
    body4Regular: Fonts.Regular18,
    caption1Regular: Fonts.Regular16,
    caption2Regular: Fonts.Regular14,
    caption3Regular: Fonts.Regular12,
    caption4Regular: Fonts.Regular10,
    headline1Semibold: Fonts.Semibold24,
    headline2Regular: Fonts.Regular22,
    headline2Medium: Fonts.Medium22,
    headline2Semibold: Fonts.Semibold22,
    headline3Semibold: Fonts.Semibold20,
    body5Regular: Fonts.Regular17,
    body5Medium: Fonts.Medium17,
    body5Semibold: Fonts.Semibold17,
    body6Regular: Fonts.Regular15,
    body6Medium: Fonts.Medium15,
    caption5Regular: Fonts.Regular13,
    caption5Medium: Fonts.Medium13,
    caption6Regular: Fonts.Regular11,
    caption6Medium: Fonts.Medium11
)

public struct SemanticFontScheme {
    public let title1Bold: UIFont
    public let title2Bold: UIFont
    public let title3Bold: UIFont
    public let title4Bold: UIFont
    public let body1Bold: UIFont
    public let body2Bold: UIFont
    public let body3Bold: UIFont
    public let body4Bold: UIFont
    public let caption1Bold: UIFont
    public let caption2Bold: UIFont
    public let caption3Bold: UIFont
    public let caption4Bold: UIFont
    public let title1Medium: UIFont
    public let title2Medium: UIFont
    public let title3Medium: UIFont
    public let title4Medium: UIFont
    public let body1Medium: UIFont
    public let body2Medium: UIFont
    public let body3Medium: UIFont
    public let body4Medium: UIFont
    public let caption1Medium: UIFont
    public let caption2Medium: UIFont
    public let caption3Medium: UIFont
    public let caption4Medium: UIFont
    public let title1Regular: UIFont
    public let title2Regular: UIFont
    public let title3Regular: UIFont
    public let title4Regular: UIFont
    public let body1Regular: UIFont
    public let body2Regular: UIFont
    public let body3Regular: UIFont
    public let body4Regular: UIFont
    public let caption1Regular: UIFont
    public let caption2Regular: UIFont
    public let caption3Regular: UIFont
    public let caption4Regular: UIFont
    public let headline1Semibold: UIFont
    public let headline2Regular: UIFont
    public let headline2Medium: UIFont
    public let headline2Semibold: UIFont
    public let headline3Semibold: UIFont
    public let body5Regular: UIFont
    public let body5Medium: UIFont
    public let body5Semibold: UIFont
    public let body6Regular: UIFont
    public let body6Medium: UIFont
    public let caption5Regular: UIFont
    public let caption5Medium: UIFont
    public let caption6Regular: UIFont
    public let caption6Medium: UIFont
}

// Design font tokens (Chat redesign 00-04); sizes 16/14/12/10 reuse the existing caption tiers.
extension SemanticFontScheme {
    public var fontLargeTitle: UIFont { headline1Semibold }
    public var fontPageTitle: UIFont { headline2Medium }
    public var fontProfileName: UIFont { headline3Semibold }
    public var fontNavTitle: UIFont { body5Medium }
    public var fontBody: UIFont { body5Regular }
    public var fontSubBody: UIFont { caption1Regular }
    public var fontAction: UIFont { body6Regular }
    public var fontSummary: UIFont { caption2Regular }
    public var fontTip: UIFont { caption5Regular }
    public var fontCaption: UIFont { caption3Regular }
    public var fontTag: UIFont { caption6Regular }
    public var fontTab: UIFont { caption4Regular }
}

// Design "size tier + weight" combos (e.g. Semibold 15/16) keep the theme size and only override the weight.
extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        if fontName.hasPrefix(".") {
            return UIFont.systemFont(ofSize: pointSize, weight: weight)
        }
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: familyName,
            .traits: [UIFontDescriptor.TraitKey.weight: weight]
        ])
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}

private enum Fonts {
    static let Bold40 = UIFont.systemFont(ofSize: 40, weight: .bold)
    static let Bold36 = UIFont.systemFont(ofSize: 36, weight: .bold)
    static let Bold34 = UIFont.systemFont(ofSize: 34, weight: .bold)
    static let Bold32 = UIFont.systemFont(ofSize: 32, weight: .bold)
    static let Bold28 = UIFont.systemFont(ofSize: 28, weight: .bold)
    static let Bold24 = UIFont.systemFont(ofSize: 24, weight: .bold)
    static let Bold20 = UIFont.systemFont(ofSize: 20, weight: .bold)
    static let Bold18 = UIFont.systemFont(ofSize: 18, weight: .bold)
    static let Bold16 = UIFont.systemFont(ofSize: 16, weight: .bold)
    static let Bold14 = UIFont.systemFont(ofSize: 14, weight: .bold)
    static let Bold12 = UIFont.systemFont(ofSize: 12, weight: .bold)
    static let Bold10 = UIFont.systemFont(ofSize: 10, weight: .bold)
    static let Medium40 = UIFont.systemFont(ofSize: 40, weight: .medium)
    static let Medium36 = UIFont.systemFont(ofSize: 36, weight: .medium)
    static let Medium34 = UIFont.systemFont(ofSize: 34, weight: .medium)
    static let Medium32 = UIFont.systemFont(ofSize: 32, weight: .medium)
    static let Medium28 = UIFont.systemFont(ofSize: 28, weight: .medium)
    static let Medium24 = UIFont.systemFont(ofSize: 24, weight: .medium)
    static let Medium20 = UIFont.systemFont(ofSize: 20, weight: .medium)
    static let Medium18 = UIFont.systemFont(ofSize: 18, weight: .medium)
    static let Medium16 = UIFont.systemFont(ofSize: 16, weight: .medium)
    static let Medium14 = UIFont.systemFont(ofSize: 14, weight: .medium)
    static let Medium12 = UIFont.systemFont(ofSize: 12, weight: .medium)
    static let Medium10 = UIFont.systemFont(ofSize: 10, weight: .medium)
    static let Regular40 = UIFont.systemFont(ofSize: 40, weight: .regular)
    static let Regular36 = UIFont.systemFont(ofSize: 36, weight: .regular)
    static let Regular34 = UIFont.systemFont(ofSize: 34, weight: .regular)
    static let Regular32 = UIFont.systemFont(ofSize: 32, weight: .regular)
    static let Regular28 = UIFont.systemFont(ofSize: 28, weight: .regular)
    static let Regular24 = UIFont.systemFont(ofSize: 24, weight: .regular)
    static let Regular20 = UIFont.systemFont(ofSize: 20, weight: .regular)
    static let Regular18 = UIFont.systemFont(ofSize: 18, weight: .regular)
    static let Regular16 = UIFont.systemFont(ofSize: 16, weight: .regular)
    static let Regular14 = UIFont.systemFont(ofSize: 14, weight: .regular)
    static let Regular12 = UIFont.systemFont(ofSize: 12, weight: .regular)
    static let Regular10 = UIFont.systemFont(ofSize: 10, weight: .regular)
    static let Semibold24 = UIFont.systemFont(ofSize: 24, weight: .semibold)
    static let Regular22 = UIFont.systemFont(ofSize: 22, weight: .regular)
    static let Medium22 = UIFont.systemFont(ofSize: 22, weight: .medium)
    static let Semibold22 = UIFont.systemFont(ofSize: 22, weight: .semibold)
    static let Semibold20 = UIFont.systemFont(ofSize: 20, weight: .semibold)
    static let Regular17 = UIFont.systemFont(ofSize: 17, weight: .regular)
    static let Medium17 = UIFont.systemFont(ofSize: 17, weight: .medium)
    static let Semibold17 = UIFont.systemFont(ofSize: 17, weight: .semibold)
    static let Regular15 = UIFont.systemFont(ofSize: 15, weight: .regular)
    static let Medium15 = UIFont.systemFont(ofSize: 15, weight: .medium)
    static let Regular13 = UIFont.systemFont(ofSize: 13, weight: .regular)
    static let Medium13 = UIFont.systemFont(ofSize: 13, weight: .medium)
    static let Regular11 = UIFont.systemFont(ofSize: 11, weight: .regular)
    static let Medium11 = UIFont.systemFont(ofSize: 11, weight: .medium)
}