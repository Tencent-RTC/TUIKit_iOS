import CoreImage
import UIKit

private extension CGImage { static func from(_ image: UIImage) -> CGImage? { image.cgImage } }

/// Local drawing helpers for the voice-changer panel. Everything here is a pure
/// Core Graphics render so the UI works even before the design team ships the
/// final 立绘 assets — a gradient placeholder and a parameter-derived
/// "声纹" fingerprint stand in for the portrait / saved-voice art.
///
/// ⚠️ 全程模拟：试听 / 试说无真实变声样音；基础 / 自定义声音会把音调 · 共振峰透传给引擎
/// (`VoiceLoungeVoiceTuner`)。
enum VoiceChangerArt {
    /// 会员钻石角标：平顶冠部 + 腰线 + 尖底亭部的宝石，粉红渐变、浅色刻面线，右上角白色闪光。
    static let gemImage: UIImage = {
        let size = CGSize(width: 40, height: 34)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let w = size.width
            let h = size.height
            let gw = w * 0.9
            let gh = h * 0.84
            let cx = w / 2
            let left = cx - gw / 2
            let right = cx + gw / 2
            let top = (h - gh) / 2
            let bottom = top + gh
            let girdle = top + gh * 0.34
            let crownHalf = gw * 0.27
            let gem = UIBezierPath()
            gem.move(to: CGPoint(x: cx - crownHalf, y: top))
            gem.addLine(to: CGPoint(x: cx + crownHalf, y: top))
            gem.addLine(to: CGPoint(x: right, y: girdle))
            gem.addLine(to: CGPoint(x: cx, y: bottom))
            gem.addLine(to: CGPoint(x: left, y: girdle))
            gem.close()
            cg.saveGState()
            gem.addClip()
            let colors = [UIColor(hex: 0xFFA3B1), UIColor(hex: 0xFF4D6A), UIColor(hex: 0xE0244A)].map(\.cgColor)
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.45, 1])
            {
                cg.drawLinearGradient(
                    gradient, start: CGPoint(x: cx, y: top), end: CGPoint(x: cx, y: bottom), options: [])
            }
            cg.restoreGState()
            let facets = UIBezierPath()
            facets.move(to: CGPoint(x: left + gw * 0.04, y: girdle))
            facets.addLine(to: CGPoint(x: right - gw * 0.04, y: girdle))
            facets.move(to: CGPoint(x: cx - crownHalf, y: top))
            facets.addLine(to: CGPoint(x: cx - gw * 0.14, y: girdle))
            facets.addLine(to: CGPoint(x: cx, y: bottom))
            facets.move(to: CGPoint(x: cx + crownHalf, y: top))
            facets.addLine(to: CGPoint(x: cx + gw * 0.14, y: girdle))
            facets.addLine(to: CGPoint(x: cx, y: bottom))
            facets.lineWidth = 1.6
            facets.lineJoinStyle = .round
            UIColor.white.withAlphaComponent(0.43).setStroke()
            facets.stroke()
            let sx = cx + gw * 0.2
            let sy = top + gh * 0.24
            let r = min(w, h) * 0.17
            let k = r * 0.08
            let spark = UIBezierPath()
            spark.move(to: CGPoint(x: sx, y: sy - r))
            spark.addQuadCurve(to: CGPoint(x: sx + r, y: sy), controlPoint: CGPoint(x: sx + k, y: sy - k))
            spark.addQuadCurve(to: CGPoint(x: sx, y: sy + r), controlPoint: CGPoint(x: sx + k, y: sy + k))
            spark.addQuadCurve(to: CGPoint(x: sx - r, y: sy), controlPoint: CGPoint(x: sx - k, y: sy + k))
            spark.addQuadCurve(to: CGPoint(x: sx, y: sy - r), controlPoint: CGPoint(x: sx - k, y: sy - k))
            spark.close()
            UIColor.white.setFill()
            spark.fill()
        }
    }()
    /// A diagonal gradient image used as a fallback cover / avatar.
    static func gradientImage(_ colors: [UIColor], size: CGSize) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let cgColors = (colors.isEmpty ? [UIColor.gray, UIColor.darkGray] : colors).map(\.cgColor)
            guard
                let gradient = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors as CFArray, locations: nil)
            else { return }
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        }
    }

    /// Resolves a portrait asset, falling back to a gradient placeholder.
    /// 立绘按目标宽高比「靠顶部」裁剪：UIImageView 用 scaleAspectFill 居中会把头顶切掉，
    /// 预裁成卡片比例并偏上保留头部，露出完整头像（对齐产品反馈：截头像要再往上点）。
    static func portrait(named name: String, gradient: [UIColor], size: CGSize) -> UIImage {
        guard let image = LiveKitResources.image(named: name) else { return gradientImage(gradient, size: size) }
        return topCropped(image, toAspect: size)
    }

    /// 按目标宽高比裁剪：竖图裁高时锚定顶部（保留 8% 余量，不贴头顶切），横图裁宽时水平居中。
    private static func topCropped(_ image: UIImage, toAspect target: CGSize) -> UIImage {
        guard let cg = image.cgImage, target.width > 0, target.height > 0 else { return image }
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        let targetRatio = target.width / target.height
        let imageRatio = w / h
        let cropRect: CGRect
        if abs(targetRatio - 1) < 0.05 {
            // 方形 / 圆形头像：取上部以脸为中心的正方形（边长 = 短边 78%），头顶到圆边留空隙。
            // 与 Android `VoicePortrait.avatar` 同参。
            let side = min(w, h) * 0.78
            cropRect = CGRect(x: (w - side) / 2, y: 0, width: side, height: side)
        } else if imageRatio > targetRatio {
            let cropWidth = h * targetRatio
            cropRect = CGRect(x: (w - cropWidth) / 2, y: 0, width: cropWidth, height: h)
        } else {
            let cropHeight = w / targetRatio
            cropRect = CGRect(x: 0, y: (h - cropHeight) * 0.08, width: w, height: cropHeight)
        }
        guard let cropped = cg.cropping(to: cropRect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }

    private static var blurCache: [String: UIImage] = [:]

    /// 立绘的「虚化弥散」版本：强下采样后交给上层放大（天然虚化），再提饱和提亮，用作
    /// 中心卡背后的氛围底，让卡片底色化开、与面板背景之间不留硬边。
    ///
    /// 调色与 Android `CardGlowView` 严格同参：先 `setSaturation(1.35)`，再按
    /// `scale 1.18 / offset 24` 提亮；不额外做高斯模糊——8×11 的位图再模糊会把各角色
    /// 的主色抹平成同一片灰雾，双端颜色就对不上了。
    static func blurredPortrait(named name: String, gradient: [UIColor]) -> UIImage {
        if let cached = blurCache[name] { return cached }
        let source = portrait(named: name, gradient: gradient, size: CGSize(width: 180, height: 240))
        let tiny = CGSize(width: 8, height: 11)
        let small = UIGraphicsImageRenderer(size: tiny).image { _ in source.draw(in: CGRect(origin: .zero, size: tiny))
        }
        var result = small
        if let input = small.cgImage {
            let context = CIContext(options: nil)
            var ci = CIImage(cgImage: input)
            let extent = ci.extent
            if let controls = CIFilter(name: "CIColorControls") {
                controls.setValue(ci, forKey: kCIInputImageKey)
                controls.setValue(1.35, forKey: kCIInputSaturationKey)
                if let output = controls.outputImage { ci = output }
            }
            if let matrix = CIFilter(name: "CIColorMatrix") {
                let scale = 1.18
                let bias = 24.0 / 255
                matrix.setValue(ci, forKey: kCIInputImageKey)
                matrix.setValue(CIVector(x: scale, y: 0, z: 0, w: 0), forKey: "inputRVector")
                matrix.setValue(CIVector(x: 0, y: scale, z: 0, w: 0), forKey: "inputGVector")
                matrix.setValue(CIVector(x: 0, y: 0, z: scale, w: 0), forKey: "inputBVector")
                matrix.setValue(CIVector(x: bias, y: bias, z: bias, w: 0), forKey: "inputBiasVector")
                if let output = matrix.outputImage { ci = output }
            }
            if let cg = context.createCGImage(ci, from: extent) { result = UIImage(cgImage: cg) }
        }
        blurCache[name] = result
        return result
    }

    /// Parameter-derived "声纹" cover for custom / saved voices. Hue follows pitch,
    /// the waveform density / brightness follows thickness (mirrors the Android
    /// `fingerprint(p, f)`).
    static func fingerprint(pitch: Double, thickness: Double, size: CGFloat = 160) -> UIImage {
        let s = size
        let hue = CGFloat((pitch + 10) / 20).clampedUnit
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: s, height: s))
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let top = UIColor(
                hue: 0.78 + hue * 0.1, saturation: 0.72, brightness: 0.82 + CGFloat(thickness) * 0.08, alpha: 1)
            let bottom = UIColor(
                hue: 0.9 + hue * 0.05, saturation: 0.85, brightness: 0.5 + CGFloat(thickness) * 0.06, alpha: 1)
            if let g = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray,
                locations: nil)
            {
                cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: s, y: s), options: [])
            }
            // Faint grid.
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.14).cgColor)
            cg.setLineWidth(1)
            for i in 1..<4 {
                let v = s * CGFloat(i) / 4
                cg.move(to: CGPoint(x: v, y: 0));
                cg.addLine(to: CGPoint(x: v, y: s))
                cg.move(to: CGPoint(x: 0, y: v));
                cg.addLine(to: CGPoint(x: s, y: v))
            }
            cg.strokePath()
            // Two sine waves — amplitude from thickness, frequency from pitch.
            let amp = 8 + (1 - CGFloat(thickness)) * 9
            let freq = 2 + hue * 7
            for k in 0..<2 {
                let alpha: CGFloat = k == 0 ? 0.42 : 0.22
                cg.setStrokeColor(UIColor.white.withAlphaComponent(alpha).cgColor)
                cg.setLineWidth(k == 0 ? 2.2 : 1.2)
                var x: CGFloat = 0
                var started = false
                while x <= s {
                    let t = x / s
                    let y = s * 0.74 + sin(t * .pi * freq + CGFloat(k)) * amp * sin(t * .pi)
                    if !started {
                        cg.move(to: CGPoint(x: x, y: y));
                        started = true
                    } else {
                        cg.addLine(to: CGPoint(x: x, y: y))
                    }
                    x += 2
                }
                cg.strokePath()
            }
            // Position dot.
            let dx = s * 0.12 + s * 0.76 * hue
            let dy = s * 0.12 + s * 0.76 * (1 - CGFloat((thickness + 1) / 2).clampedUnit)
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: dx - 6, y: dy - 6, width: 12, height: 12))
        }
    }
}

/// Resolves a small circular thumbnail + accent tint for the currently applied
/// voice, used by the bottom-bar entry button and seat badge. Kept free of the
/// art enum so the bottom bar needn't import the carousel file privates.
func voiceChangerThumbImage(for voice: AppliedVoice) -> UIImage? {
    switch voice {
    case .original: return nil
    case .ai(let v):
        return VoiceChangerArt.portrait(named: v.coverName, gradient: v.gradient, size: CGSize(width: 64, height: 64))
    case .basicPreset(let p):
        if p.hasPortrait {
            return VoiceChangerArt.portrait(
                named: p.coverName, gradient: p.gradient, size: CGSize(width: 64, height: 64))
        }
        return VoiceChangerArt.fingerprint(pitch: Double(p.point.x) * 10, thickness: Double(p.point.y), size: 64)
    case .custom(let s): return VoiceChangerArt.fingerprint(pitch: s.pitch, thickness: s.thickness, size: 64)
    }
}

/// 变声头像的跨端同步描述（与 Android `VoiceFace` 同格式），通过房间自定义消息让全房间看到同一张变声头像。
///
/// - `ai:<角色 id>`：AI 角色立绘；
/// - `basic:<预设 id>`：基础预设立绘，id 以 monster / uncle / ether / kid / loli 为准（iOS 的
///   ethereal / bearkid 在这里映射）；
/// - `custom:<x>,<y>`：自定义声音，x = 音调、y = 厚薄，均为调音盘归一化坐标 [-1, 1]。
enum VoiceFace {
    private static let aiPrefix = "ai:"
    private static let basicPrefix = "basic:"
    private static let customPrefix = "custom:"
    private static var imageCache: [String: UIImage] = [:]

    /// 本端声音 → 同步 key；原声返回 nil。
    static func key(for voice: AppliedVoice) -> String? {
        switch voice {
        case .original: return nil
        case .ai(let v): return aiPrefix + v.id
        case .basicPreset(let p):
            return p.hasPortrait ? basicPrefix + wireID(p.id) : custom(x: Double(p.point.x), y: Double(p.point.y))
        case .custom(let s): return custom(x: s.pitch, y: s.thickness)
        }
    }

    /// 兼容旧版本只认 AI 下标的字段：非 AI 返回 -1。
    static func aiIndex(_ key: String?) -> Int {
        guard let key, key.hasPrefix(aiPrefix) else { return -1 }
        let id = String(key.dropFirst(aiPrefix.count))
        return AIVoice.catalog.firstIndex { $0.id == id } ?? -1
    }

    /// 旧版本只带 AI 下标时还原成 key。
    static func fromAIIndex(_ index: Int) -> String? {
        AIVoice.catalog.indices.contains(index) ? aiPrefix + AIVoice.catalog[index].id : nil
    }

    /// 同步 key → 麦位头像；无法识别时返回 nil，麦位回退真实头像。
    static func image(for key: String?) -> UIImage? {
        guard let key, let voice = appliedVoice(for: key) else { return nil }
        if let cached = imageCache[key] { return cached }
        let image = voiceChangerThumbImage(for: voice)
        if let image { imageCache[key] = image }
        return image
    }

    private static func appliedVoice(for key: String) -> AppliedVoice? {
        if key.hasPrefix(aiPrefix) {
            let id = String(key.dropFirst(aiPrefix.count))
            return AIVoice.catalog.first { $0.id == id }.map { .ai($0) }
        }
        if key.hasPrefix(basicPrefix) {
            let id = String(key.dropFirst(basicPrefix.count))
            return FormantPreset.cards.first { wireID($0.id) == id }.map { .basicPreset($0) }
        }
        if key.hasPrefix(customPrefix) {
            let parts = key.dropFirst(customPrefix.count).split(separator: ",")
            guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) else { return nil }
            return .custom(SavedVoice(id: "peer", name: "", pitch: min(max(x, -1), 1), thickness: min(max(y, -1), 1)))
        }
        return nil
    }

    private static func wireID(_ id: String) -> String {
        switch id {
        case "ethereal": return "ether"
        case "bearkid": return "kid"
        default: return id
        }
    }

    private static func custom(x: Double, y: Double) -> String {
        customPrefix + String(format: "%.3f,%.2f", min(max(x, -1), 1), min(max(y, -1), 1))
    }
}

func voiceChangerTint(for voice: AppliedVoice) -> UIColor {
    switch voice {
    case .original: return .white
    case .ai(let v): return v.gradient.first ?? .white
    case .basicPreset(let p): return p.gradient.first ?? .white
    case .custom(let s): return s.gradient.first ?? .white
    }
}

extension CGFloat { fileprivate var clampedUnit: CGFloat { Swift.min(1, Swift.max(0, self)) } }

private extension UIColor {
    convenience init(hex: Int) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Shared small views

/// Circular voice thumbnail (对标 .vc2-th)：角色立绘 / 声纹封面 / 「原声」文字占位；
/// 选中态白描边、应用态右下角绿点。
final class VoiceThumbView: UIControl {
    var onTap: (() -> Void)?

    private let ring = UIView()
    private let imageView = UIImageView()
    private let placeholder = LiveText(.caption, tone: .secondary, alignment: .center)
    private let dot = UIView()

    init(image: UIImage?, placeholderText: String?, locked: Bool = false) {
        super.init(frame: .zero)
        ring.isUserInteractionEnabled = false
        ring.layer.cornerRadius = 23
        ring.layer.borderWidth = 2
        ring.layer.borderColor = UIColor.clear.cgColor
        addSubview(ring)

        imageView.isUserInteractionEnabled = false
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 20
        imageView.backgroundColor = VoiceLoungeColor.overlaySoft
        imageView.image = image
        addSubview(imageView)

        placeholder.text = placeholderText
        placeholder.isHidden = image != nil || placeholderText == nil
        placeholder.isUserInteractionEnabled = false
        addSubview(placeholder)

        dot.backgroundColor = UIColor(hex: 0x2FD39A)
        dot.layer.cornerRadius = 6
        dot.layer.borderWidth = 2
        dot.layer.borderColor = UIColor(hex: 0x100D1A).cgColor
        dot.isHidden = true
        dot.isUserInteractionEnabled = false
        addSubview(dot)

        if locked {
            let badge = UILabel()
            badge.text = "🔒"
            badge.font = .systemFont(ofSize: 9)
            badge.textAlignment = .center
            badge.backgroundColor = UIColor.black.withAlphaComponent(0.55)
            badge.layer.cornerRadius = 8
            badge.clipsToBounds = true
            badge.isUserInteractionEnabled = false
            addSubview(badge)
            badge.snp.makeConstraints { make in
                make.top.trailing.equalToSuperview()
                make.size.equalTo(16)
            }
        }

        snp.makeConstraints { make in make.size.equalTo(46) }
        ring.snp.makeConstraints { make in make.edges.equalToSuperview() }
        imageView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(40)
        }
        placeholder.snp.makeConstraints { make in make.edges.equalTo(imageView) }
        dot.snp.makeConstraints { make in
            make.trailing.bottom.equalTo(imageView).offset(2)
            make.size.equalTo(12)
        }
        addTarget(self, action: #selector(tap), for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSelected(_ selected: Bool) {
        ring.layer.borderColor = (selected ? UIColor.white : .clear).cgColor
        transform = selected ? CGAffineTransform(scaleX: 1.12, y: 1.12) : .identity
    }

    func setApplied(_ applied: Bool) { dot.isHidden = !applied }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.7 : 1 } }

    @objc private func tap() { onTap?() }
}

/// 交互稿定义的等级胶囊，轮播和网格共用配色。
final class VoiceTierBadge: UIView {
    private let gradient = CAGradientLayer()

    convenience init(tier: AIVoiceTier) {
        let color: UIColor
        switch tier {
        case .basic: color = UIColor(hex: 0x6EE7C8)
        case .advanced: color = UIColor(hex: 0xC4B5FD)
        case .flagship: color = UIColor(hex: 0xFFD36E)
        }
        self.init(text: tier.rawValue, color: color)
        backgroundColor = UIColor.black.withAlphaComponent(0.62)
        layer.borderWidth = 1
        layer.borderColor = color.withAlphaComponent(tier == .flagship ? 0.58 : 0.46).cgColor
    }

    init(text: String, color: UIColor, colors: [UIColor] = []) {
        super.init(frame: .zero)
        let height: CGFloat = 16
        layer.cornerRadius = height / 2
        clipsToBounds = true
        isUserInteractionEnabled = false
        if !colors.isEmpty {
            gradient.colors = colors.map(\.cgColor)
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            layer.addSublayer(gradient)
        }

        let label = UILabel()
        label.text = text
        label.textColor = color
        label.textAlignment = .center
        label.font = VoiceLoungeFont.scaled(.systemFont(ofSize: 10, weight: .semibold))
        addSubview(label)
        label.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(5)
            make.centerY.equalToSuperview()
        }
        snp.makeConstraints { make in
            make.height.equalTo(height)
            make.width.greaterThanOrEqualTo(42)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

extension UIFont {
    /// 粗斜体变体，用于 VoiceChanger 角标等需要强调 + 斜体的文案。模块内可用。
    var voiceChangerBoldItalic: UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits([.traitBold, .traitItalic]) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}

/// 适合 / 分类 chip。用内边距绘制文字（不用首尾空格，UILabel 会忽略尾随空格导致文字偏右）。
final class VoicePillLabel: UILabel {
    enum Style { case filled, outline }

    private let style: Style
    private let horizontalPadding: CGFloat
    private let height: CGFloat

    init(text: String, selected: Bool = false, style: Style = .filled) {
        self.style = style
        horizontalPadding = style == .filled ? 16 : 8
        height = style == .filled ? 30 : 22
        super.init(frame: .zero)
        self.text = text
        font = VoiceLoungeFont.scaled(.systemFont(ofSize: style == .filled ? 14 : 12))
        textAlignment = .center
        layer.cornerRadius = height / 2
        clipsToBounds = true
        if style == .outline {
            textColor = UIColor.white.withAlphaComponent(0.75)
            layer.borderWidth = 1
            layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        } else {
            setSelected(selected)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSelected(_ selected: Bool) {
        guard style == .filled else { return }
        if selected {
            backgroundColor = .white
            textColor = UIColor(hex: 0x1A1626)
            font = VoiceLoungeFont.scaled(.systemFont(ofSize: 14, weight: .semibold))
        } else {
            backgroundColor = UIColor.white.withAlphaComponent(0.1)
            textColor = UIColor.white.withAlphaComponent(0.7)
            font = VoiceLoungeFont.scaled(.systemFont(ofSize: 14))
        }
        invalidateIntrinsicContentSize()
    }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.insetBy(dx: horizontalPadding, dy: 0)) }

    override var intrinsicContentSize: CGSize {
        let base = super.intrinsicContentSize
        return CGSize(width: ceil(base.width) + horizontalPadding * 2, height: height)
    }
}
