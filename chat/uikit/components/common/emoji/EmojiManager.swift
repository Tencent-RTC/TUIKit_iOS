import Foundation
import UIKit
class EmojiData: NSObject {
    public var name: String?
    var localizableName: String?
    public var path: String?
    public var url: String?

    public convenience init(key: String, emojiName: String, url: String) {
        self.init()
        self.name = key
        self.localizableName = emojiName
        self.url = url
    }
}

class EmojiTextAttachment: NSTextAttachment {
    private static let verticalOffsetRatio: CGFloat = 0.4

    var faceCellData: EmojiData?
    var emojiTag: String?
    var emojiSize: CGSize = .zero
    /// 为 true 时按 `bounds` 排版（由 `EmojiManager.applyInlineEmojiLayout` 设置），否则沿用默认尺寸
    var usesExplicitBounds = false
    /// 已替换为裁掉透明边的内联图，避免重复裁切
    var usesTrimmedImage = false
    override public func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect, glyphPosition position: CGPoint, characterIndex charIndex: Int) -> CGRect {
        if usesExplicitBounds, !bounds.isEmpty {
            return bounds
        }
        return CGRect(x: 0, y: -Self.verticalOffsetRatio * lineFrag.size.height, width: defaultEmojiSize.width, height: defaultEmojiSize.height)
    }
}

class EmojiManager {
    public static let shared = EmojiManager()

    private static let emojiCodeAttachmentSize: CGFloat = 20

    private static let emojiCodeAttachmentVerticalOffset: CGFloat = -4

    // 摘要类文本表情：14pt 字号 → 17pt 绘制，裁掉柔光边后可视约 1.25 倍汉字字面，且不撑高单行
    private static let styledAttachmentSizeRatio: CGFloat = 1.2
    func createAttributedStringFromEmojiData(_ emoji: EmojiData) -> NSAttributedString {
        let emojiTextAttachment = EmojiTextAttachment()
        emojiTextAttachment.faceCellData = emoji
        emojiTextAttachment.emojiTag = emoji.name
        emojiTextAttachment.image = EmojiManager.cachedImage(for: emoji) ?? UIImage()
        emojiTextAttachment.emojiSize = defaultEmojiSize
        return NSAttributedString(attachment: emojiTextAttachment)
    }

    func createAttributedStringWithTextAndStyle(text: String, withFont textFont: UIFont, textColor: UIColor) -> NSMutableAttributedString {
        guard !text.isEmpty else {
            print("createAttributedStringWithTextAndStyle failed, current text is nil")
            return NSMutableAttributedString(string: "")
        }
        let attributeString = NSMutableAttributedString(string: text)
        let allFaces = getAllEmojis()
        guard !allFaces.isEmpty else {
            attributeString.addAttribute(.font, value: textFont, range: NSRange(location: 0, length: attributeString.length))
            return attributeString
        }
        let regexEmoji = EmojiManager.getEmojiRegex()
        do {
            let regex = try NSRegularExpression(pattern: regexEmoji, options: .caseInsensitive)
            let results = regex.matches(in: text, options: [], range: NSRange(location: 0, length: text.count))
            var imageArray = [(range: NSRange, imageStr: NSAttributedString)]()
            for match in results {
                let range = match.range
                let subStr = (text as NSString).substring(with: range)
                for face in allFaces {
                    if face.name == subStr || face.localizableName == subStr {
                        let emojiTextAttachment = EmojiTextAttachment()
                        emojiTextAttachment.faceCellData = face
                        emojiTextAttachment.emojiTag = face.name
                        if let path = face.path {
                            emojiTextAttachment.image = EmojiCache.shared.getImageFromCache(path)
                        } else if let url = face.url {
                            emojiTextAttachment.image = EmojiCache.shared.getImageFromCache(url)
                        }
                        emojiTextAttachment.emojiSize = defaultEmojiSize
                        let imageStr = NSAttributedString(attachment: emojiTextAttachment)
                        imageArray.append((range, imageStr))
                        break
                    }
                }
            }
            var locations = [(originRange: NSRange, originStr: NSAttributedString, currentStr: NSAttributedString)]()
            for item in imageArray.reversed() {
                let originRange = item.range
                let originStr = attributeString.attributedSubstring(from: originRange)
                let currentStr = item.imageStr
                locations.insert((originRange, originStr, currentStr), at: 0)
                attributeString.replaceCharacters(in: originRange, with: currentStr)
            }
            var offsetLocation = 0
            for location in locations {
                var currentRange = location.originRange
                currentRange.location += offsetLocation
                currentRange.length = location.currentStr.length
                offsetLocation += location.currentStr.length - location.originStr.length
            }
            attributeString.addAttribute(.font, value: textFont, range: NSRange(location: 0, length: attributeString.length))
            attributeString.addAttribute(.foregroundColor, value: textColor, range: NSRange(location: 0, length: attributeString.length))
        } catch {
            print("Regex error: \(error.localizedDescription)")
        }
        return attributeString
    }

    func createAttributedStringFromEmojiCodes(from text: String) -> NSAttributedString {
        let pattern = "\\[TUIEmoji_[^\\]]+\\]"
        let regex = try? NSRegularExpression(pattern: pattern, options: [])
        let nsString = text as NSString
        let matches = regex?.matches(in: text, options: [], range: NSRange(location: 0, length: nsString.length)) ?? []
        let attributedString = NSMutableAttributedString()
        var lastIndex = 0
        for match in matches {
            if match.range.location > lastIndex {
                let textRange = NSRange(location: lastIndex, length: match.range.location - lastIndex)
                let textString = nsString.substring(with: textRange)
                attributedString.append(NSAttributedString(string: textString))
            }
            let emojiCode = nsString.substring(with: match.range)
            if let emojiData = getAllEmojis().first(where: { $0.name == emojiCode }),
               let image = EmojiManager.cachedImage(for: emojiData)
            {

                let attachment = EmojiTextAttachment()
                attachment.image = image
                attachment.emojiTag = emojiCode
                attachment.faceCellData = emojiData
                attachment.emojiSize = defaultEmojiSize
                attachment.bounds = CGRect(x: 0, y: Self.emojiCodeAttachmentVerticalOffset, width: Self.emojiCodeAttachmentSize, height: Self.emojiCodeAttachmentSize)
                let imageString = NSAttributedString(attachment: attachment)
                attributedString.append(imageString)
            } else {
                attributedString.append(NSAttributedString(string: emojiCode))
            }
            lastIndex = match.range.location + match.range.length
        }
        if lastIndex < nsString.length {
            let textRange = NSRange(location: lastIndex, length: nsString.length - lastIndex)
            let textString = nsString.substring(with: textRange)
            attributedString.append(NSAttributedString(string: textString))
        }
        return attributedString
    }

    /// 单行摘要类文本（会话列表 lastMsg、合并转发摘要、搜索结果）里的表情：
    /// 可视约 1.25 倍汉字字面，以字形中线居中，不撑高行。
    func createStyledAttributedString(fromEmojiCodes text: String, font: UIFont, textColor: UIColor) -> NSAttributedString {
        let source = createAttributedStringFromEmojiCodes(from: text)
        let mutable = NSMutableAttributedString(attributedString: source)
        let fullRange = NSRange(location: 0, length: mutable.length)
        let emojiSize = (font.pointSize * Self.styledAttachmentSizeRatio).rounded()
        let centerY = (font.ascender + font.descender) / 2
        let emojiBounds = CGRect(x: 0, y: centerY - emojiSize / 2, width: emojiSize, height: emojiSize)
        mutable.enumerateAttribute(.attachment, in: fullRange, options: []) { value, range, _ in
            if let attachment = value as? NSTextAttachment {
                Self.prepareInlineAttachment(attachment)
                attachment.bounds = emojiBounds
            } else {
                mutable.addAttribute(.font, value: font, range: range)
                mutable.addAttribute(.foregroundColor, value: textColor, range: range)
            }
        }
        return mutable
    }

    /// 让附件按显式 bounds 排版，并换成裁掉透明边的内联图
    private static func prepareInlineAttachment(_ attachment: NSTextAttachment) {
        guard let emojiAttachment = attachment as? EmojiTextAttachment else { return }
        emojiAttachment.usesExplicitBounds = true
        if !emojiAttachment.usesTrimmedImage, let image = emojiAttachment.image {
            emojiAttachment.image = inlineTrimmedImage(image, key: emojiAttachment.emojiTag)
            emojiAttachment.usesTrimmedImage = true
        }
    }

    /// 文本内联表情的统一排版（消息气泡、输入框共用）：
    /// - 整段使用固定行高 `lineHeight`，表情不超过行高，且下沿不低于字体 descender，含表情的行不会被撑高；
    /// - 表情在行框内垂直居中；文字通过 baselineOffset 抬升到行框中线，与表情视觉对齐；
    /// - 纯文字行与含表情行的排版位置一致，插入/删除表情时文字不会上下跳动；
    /// - 素材四周约 12% 是透明边 + 柔光描边：内联时裁掉（`inlineTrimRatio`，边缘做淡出），表情主体占满绘制区域，
    ///   相邻表情几乎紧挨。微信真机实测：表情主体 ≈ 1.3 倍汉字字面，步进 ≈ 1.4 倍。
    ///   （附件字符上的 .kern 不生效，所以只能靠裁边收紧间距）
    /// 注意：UITextView 需使用 TextKit 1，TextKit 2 下 baselineOffset 会压缩纯文字行高。
    func applyInlineEmojiLayout(
        to text: NSMutableAttributedString,
        font: UIFont,
        textColor: UIColor,
        emojiSize: CGFloat,
        lineHeight: CGFloat,
        alignment: NSTextAlignment = .natural
    ) {
        let fullRange = NSRange(location: 0, length: text.length)
        let size = min(emojiSize, lineHeight)
        let emojiBounds = CGRect(x: 0, y: font.descender + (lineHeight - size) / 2, width: size, height: size)
        let textBaselineOffset = max(0, (lineHeight - font.lineHeight) / 2)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        text.removeAttribute(.baselineOffset, range: fullRange)
        text.addAttributes([.font: font, .foregroundColor: textColor, .paragraphStyle: paragraph], range: fullRange)
        text.enumerateAttribute(.attachment, in: fullRange, options: []) { value, range, _ in
            if let attachment = value as? NSTextAttachment {
                Self.prepareInlineAttachment(attachment)
                attachment.bounds = emojiBounds
            } else {
                text.addAttribute(.baselineOffset, value: textBaselineOffset, range: range)
            }
        }
    }

    /// 内联表情每边裁掉的比例：素材四周约 5% 全透明 + 7% 柔光描边，裁到主体边缘附近
    private static let inlineTrimRatio: CGFloat = 0.12

    /// 裁切后边缘淡出宽度（占边长比例），避免柔光描边被切出硬边
    private static let inlineFadeRatio: CGFloat = 0.04

    /// 主体像素的 alpha 阈值；裁切不超过主体外的留白，避免裁到图案
    private static let inlineBodyAlphaThreshold: UInt8 = 180

    private static var inlineTrimmedImageCache: [String: UIImage] = [:]

    private static func inlineTrimmedImage(_ image: UIImage, key: String?) -> UIImage {
        if let key = key, let cached = inlineTrimmedImageCache[key] {
            return cached
        }
        guard let cgImage = image.cgImage else { return image }
        let width = cgImage.width
        let height = cgImage.height
        guard let crop = inlineCropRect(of: cgImage) else { return image }
        let cropWidth = crop.width
        let cropHeight = crop.height
        let fade = max(1, Int(CGFloat(min(cropWidth, cropHeight)) * inlineFadeRatio))
        guard let context = CGContext(
            data: nil, width: cropWidth, height: cropHeight, bitsPerComponent: 8, bytesPerRow: cropWidth * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else {
            return image
        }
        // crop 为自上而下的像素坐标；CGContext 原点在左下
        context.draw(cgImage, in: CGRect(x: -crop.x, y: -(height - crop.y - cropHeight), width: width, height: height))
        // 边缘 fade 像素内按距离线性淡出（预乘 alpha，四个通道同乘）
        let pixels = data.bindMemory(to: UInt8.self, capacity: cropWidth * cropHeight * 4)
        for y in 0..<cropHeight {
            let dy = min(y, cropHeight - 1 - y)
            for x in 0..<cropWidth {
                let distance = min(dy, min(x, cropWidth - 1 - x))
                guard distance < fade else { continue }
                let factor = Double(distance + 1) / Double(fade + 1)
                let offset = (y * cropWidth + x) * 4
                for channel in 0..<4 {
                    pixels[offset + channel] = UInt8(Double(pixels[offset + channel]) * factor)
                }
            }
        }
        guard let output = context.makeImage() else { return image }
        let result = UIImage(cgImage: output, scale: image.scale, orientation: image.imageOrientation)
        if let key = key {
            inlineTrimmedImageCache[key] = result
        }
        return result
    }

    /// 内联裁切窗口（自上而下的像素坐标）。默认四周各裁 `inlineTrimRatio`；
    /// 个别表情的装饰（汗滴、ZZ、火花等）伸到素材边缘，对称裁会切到图案——此时窗口大小不变，
    /// 只在主体允许的范围内平移窗口去包住装饰，保证所有表情主体一样大（不再因少裁而显小）。
    private static func inlineCropRect(of cgImage: CGImage) -> (x: Int, y: Int, width: Int, height: Int)? {
        let width = cgImage.width
        let height = cgImage.height
        let inset = Int((CGFloat(min(width, height)) * inlineTrimRatio).rounded(.down))
        guard inset > 0, let alpha = alphaPixels(of: cgImage) else { return nil }
        let threshold = inlineBodyAlphaThreshold
        var minX = width, minY = height, maxX = -1, maxY = -1
        var columnCounts = [Int](repeating: 0, count: width)
        var rowCounts = [Int](repeating: 0, count: height)
        for y in 0..<height {
            for x in 0..<width where alpha[y * width + x] > threshold {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
                columnCounts[x] += 1
                rowCounts[y] += 1
            }
        }
        guard maxX >= 0 else { return nil }
        let symmetricCutsArtwork = minX < inset || minY < inset || maxX >= width - inset || maxY >= height - inset
        guard symmetricCutsArtwork else {
            return (inset, inset, width - inset * 2, height - inset * 2)
        }
        // 主体：投影宽度超过另一维 25% 的行列（排除细小装饰）
        let bodyColumns = columnCounts.indices.filter { CGFloat(columnCounts[$0]) > CGFloat(height) * 0.25 }
        let bodyRows = rowCounts.indices.filter { CGFloat(rowCounts[$0]) > CGFloat(width) * 0.25 }
        guard let bodyMinX = bodyColumns.first, let bodyMaxX = bodyColumns.last,
              let bodyMinY = bodyRows.first, let bodyMaxY = bodyRows.last else { return nil }
        let side = max(min(width, height) - inset * 2, bodyMaxX - bodyMinX + 1, bodyMaxY - bodyMinY + 1)
        // 窗口中心尽量对准全部图案（含装饰）的中心，但不能切到主体，也不能越出素材
        func origin(artMin: Int, artMax: Int, bodyMin: Int, bodyMax: Int, length: Int) -> Int {
            let lower = max(0, bodyMax + 1 - side)
            let upper = max(lower, min(bodyMin, length - side))
            let wanted = Int((CGFloat(artMin + artMax + 1) / 2 - CGFloat(side) / 2).rounded())
            return min(max(wanted, lower), upper)
        }
        let cropX = origin(artMin: minX, artMax: maxX, bodyMin: bodyMinX, bodyMax: bodyMaxX, length: width)
        let cropY = origin(artMin: minY, artMax: maxY, bodyMin: bodyMinY, bodyMax: bodyMaxY, length: height)
        return (cropX, cropY, min(side, width - cropX), min(side, height - cropY))
    }

    /// 逐像素 alpha（自上而下）
    private static func alphaPixels(of cgImage: CGImage) -> [UInt8]? {
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            ) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }

    func createLocalizedStringFromEmojiCodes(_ text: String) -> String {
        let regex = try? NSRegularExpression(pattern: EmojiManager.getEmojiRegex(), options: [])
        let nsString = text as NSString
        let matches = regex?.matches(in: text, options: [], range: NSRange(location: 0, length: nsString.length)) ?? []
        var result = text
        for match in matches.reversed() {
            let emojiCode = nsString.substring(with: match.range)
            if let emojiData = getAllEmojis().first(where: { $0.name == emojiCode }),
               let localizedName = emojiData.localizableName
            {
                result = (result as NSString).replacingCharacters(in: match.range, with: localizedName)
            }
        }
        return result
    }

    private init() {}
    private func getStickerFromCache(_ path: String) -> UIImage {
        return EmojiCache.shared.getImageFromCache(path) ?? UIImage()
    }

    static func cachedImage(for emoji: EmojiData) -> UIImage? {
        if let path = emoji.path, !path.isEmpty {
            return EmojiCache.shared.getImageFromCache(path)
        }
        if let url = emoji.url, !url.isEmpty {
            return EmojiCache.shared.getImageFromCache(url)
        }
        return nil
    }

    private static func getEmojiRegex() -> String {
        return "\\[[a-zA-Z0-9_\\u4e00-\\u9fa5]+\\]"
    }
}

extension EmojiManager {
    private static let kRecentEmojiKey = "recent_emoji_list"

    private static let chineseElementEmojiKeys: Set<String> = [
        "[TUIEmoji_Rich]", "[TUIEmoji_Bless]", "[TUIEmoji_Fortune]",
        "[TUIEmoji_Convinced]", "[TUIEmoji_Prohibit]", "[TUIEmoji_666]", "[TUIEmoji_857]"
    ]

    private var userDefaults: UserDefaults { UserDefaults.standard }

    private var maxRecentCount: Int { 8 }

    func getAllEmojis() -> [EmojiData] {
        return EmojiConfig.shared.emojiGroups.flatMap { $0.emojis ?? [] }
    }

    func pickerVisibleEmojis(in group: EmojiGroup?) -> [EmojiData] {
        guard let group = group else { return [] }
        let emojis = group.emojis ?? []
        guard group.id == EmojiConfig.builtInGroupID,
              !LanguageHelper.getCurrentLanguage().hasPrefix("zh") else { return emojis }
        return emojis.filter { !EmojiManager.chineseElementEmojiKeys.contains($0.name ?? "") }
    }

    func getReactionEmojis() -> [EmojiData] {
        let group = EmojiConfig.shared.emojiGroups.first(where: { $0.supportReaction })
            ?? EmojiConfig.shared.emojiGroups.first
        return pickerVisibleEmojis(in: group)
    }

    func getPickerEmojis() -> [EmojiData] {
        return getReactionEmojis()
    }

    func getRecentEmojiDataList(groupID: String = EmojiConfig.builtInGroupID) -> [EmojiData] {
        let group = EmojiConfig.shared.getEmojiGroup(groupID)
        let visible = pickerVisibleEmojis(in: group)
        return getRecentEmojis(groupID: groupID).compactMap { id in
            visible.first(where: { $0.name == id })
        }
    }

    func getRecentEmojis(groupID: String = EmojiConfig.builtInGroupID) -> [String] {
        return userDefaults.stringArray(forKey: Self.recentKey(for: groupID)) ?? []
    }

    func addRecentEmoji(_ emoji: EmojiData, groupID: String = EmojiConfig.builtInGroupID) {
        guard let id = emoji.name else { return }
        var list = getRecentEmojis(groupID: groupID)
        list.removeAll { $0 == id }
        list.insert(id, at: 0)
        if list.count > maxRecentCount {
            list = Array(list.prefix(maxRecentCount))
        }
        userDefaults.set(list, forKey: Self.recentKey(for: groupID))
    }

    func reactionGroupID() -> String {
        return EmojiConfig.shared.emojiGroups.first(where: { $0.supportReaction })?.id
            ?? EmojiConfig.builtInGroupID
    }

    private static func recentKey(for groupID: String) -> String {
        if groupID == EmojiConfig.builtInGroupID { return kRecentEmojiKey }
        return "\(kRecentEmojiKey)_\(groupID)"
    }
}