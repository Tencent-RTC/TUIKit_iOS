import UIKit

/// A preset primary color offered by the theme color picker (WeChat palette, design 06-05).
/// Each preset carries hand-tuned own-message bubble colors; any other primary color derives
/// them with `OwnBubbleColorDeriver`.
public struct ThemeColorPreset: Equatable {
    public let nameKey: String
    public let primaryHex: String
    public let ownBubbleLightHex: String
    public let ownBubbleDarkHex: String

    public var localizedName: String { LocalizedChatString(nameKey) }
}

public enum ThemeColorPresets {
    /// WeChat brand green. Choosing it means "not customized": the built-in WeChat scheme is used.
    public static let defaultPrimaryHex = "#07C160"

    public static let all: [ThemeColorPreset] = [
        ThemeColorPreset(nameKey: "ColorRed", primaryHex: "#FA5151", ownBubbleLightHex: "#FFC2BD", ownBubbleDarkHex: "#EE6964"),
        ThemeColorPreset(nameKey: "ColorOrange", primaryHex: "#FA9D3B", ownBubbleLightHex: "#FFC896", ownBubbleDarkHex: "#E58A2E"),
        ThemeColorPreset(nameKey: "ColorYellow", primaryHex: "#FFC300", ownBubbleLightHex: "#FFDD6B", ownBubbleDarkHex: "#D6A71A"),
        ThemeColorPreset(nameKey: "ColorGreen", primaryHex: defaultPrimaryHex, ownBubbleLightHex: "#97EC68", ownBubbleDarkHex: "#2CB562"),
        ThemeColorPreset(nameKey: "ColorBlue", primaryHex: "#2782D7", ownBubbleLightHex: "#B3D7FF", ownBubbleDarkHex: "#3D9BF5"),
        ThemeColorPreset(nameKey: "ColorPurple", primaryHex: "#9270CA", ownBubbleLightHex: "#D9C8FF", ownBubbleDarkHex: "#AA7EEF"),
    ]

    public static func preset(forPrimaryHex hex: String?) -> ThemeColorPreset? {
        guard let hex = hex else { return nil }
        return all.first { $0.primaryHex.caseInsensitiveCompare(hex) == .orderedSame }
    }

    /// Own-message bubble color for a custom primary color: the preset value, or a derived one.
    public static func ownBubbleHex(primaryHex: String, isLight: Bool) -> String {
        if let preset = preset(forPrimaryHex: primaryHex) {
            return isLight ? preset.ownBubbleLightHex : preset.ownBubbleDarkHex
        }
        return OwnBubbleColorDeriver.derive(primaryHex: primaryHex, isLight: isLight)
    }
}

/// Derives a WeChat-like own-message bubble from any primary color: keeps the lightness and
/// colorfulness of the WeChat bubble (#97EC68 / #2CB562) and takes the hue of the primary color,
/// in OKLCH. Yellows are softened (light) / lifted (dark) so they do not turn muddy, cyans are
/// softened, and low-chroma primaries give a proportionally neutral bubble.
/// Same algorithm and constants on every platform; keep them in sync.
public enum OwnBubbleColorDeriver {
    private static let lightLightness = 0.861
    private static let lightChroma = 0.186
    private static let darkLightness = 0.683
    private static let darkChroma = 0.166

    public static func derive(primaryHex: String, isLight: Bool) -> String {
        let (_, chroma, hue) = oklch(hex: primaryHex)
        let saturation = min(1, chroma / 0.12)
        let yellowWeight = max(0, 1 - hueDistance(hue, 95) / 45)
        let cyanWeight = max(0, 1 - hueDistance(hue, 195) / 30)
        let lightness: Double
        let targetChroma: Double
        if isLight {
            lightness = lightLightness
            targetChroma = min(lightChroma * (1 - 0.35 * yellowWeight) * (1 - 0.45 * cyanWeight),
                               0.9 * maxChroma(lightness: lightness, hue: hue)) * saturation
        } else {
            lightness = darkLightness + 0.06 * yellowWeight
            targetChroma = min(darkChroma, 0.85 * maxChroma(lightness: lightness, hue: hue)) * saturation
        }
        let rgb = linearSRGB(lightness: lightness, chroma: targetChroma, hue: hue)
        return String(format: "#%02X%02X%02X", encode(rgb.0), encode(rgb.1), encode(rgb.2))
    }

    private static func hueDistance(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return min(d, 360 - d)
    }

    private static func oklch(hex: String) -> (Double, Double, Double) {
        let value = UInt32(hex.replacingOccurrences(of: "#", with: ""), radix: 16) ?? 0
        let r = decode(Double((value >> 16) & 0xFF))
        let g = decode(Double((value >> 8) & 0xFF))
        let b = decode(Double(value & 0xFF))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        var hue = atan2(bb, a) * 180 / .pi
        if hue < 0 { hue += 360 }
        return (lightness, (a * a + bb * bb).squareRoot(), hue)
    }

    private static func linearSRGB(lightness: Double, chroma: Double, hue: Double) -> (Double, Double, Double) {
        let a = chroma * cos(hue * .pi / 180)
        let b = chroma * sin(hue * .pi / 180)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        return (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    }

    private static func maxChroma(lightness: Double, hue: Double) -> Double {
        var low = 0.0
        var high = 0.4
        for _ in 0..<24 {
            let mid = (low + high) / 2
            let rgb = linearSRGB(lightness: lightness, chroma: mid, hue: hue)
            let inGamut = [rgb.0, rgb.1, rgb.2].allSatisfy { $0 >= -0.0001 && $0 <= 1.0001 }
            if inGamut { low = mid } else { high = mid }
        }
        return low
    }

    private static func decode(_ channel: Double) -> Double {
        let c = channel / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func encode(_ linear: Double) -> Int {
        let c = max(0, min(1, linear))
        let srgb = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
        return Int((srgb * 255).rounded())
    }
}
