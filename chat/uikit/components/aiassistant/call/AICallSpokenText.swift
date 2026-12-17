import Foundation

internal enum AICallSpokenText {
    private static let references = try! NSRegularExpression(
        pattern: "(?im)^\\s*(?:#{1,6}\\s*)?(?:\\*\\*|__)?\\s*(?:参考资料|参考文档|参考链接|相关文档|References?|Sources?)\\s*(?:\\*\\*|__)?\\s*[:：]?\\s*$"
    )
    private static let replacements: [(NSRegularExpression, String)] = [
        ("!?\\[([^\\]]*)\\]\\([^)]*\\)", "$1"),
        ("https?://\\S+", ""),
        ("(?m)^```.*$", ""),
        ("(?m)^\\s{0,3}#{1,6}\\s+", ""),
        ("(?m)^\\s*>\\s?", ""),
        ("(?m)^(\\s*)[-*+]\\s+", "$1• "),
        ("\\*\\*|__|~~|`", ""),
        ("[ \\t]+\\n", "\n"),
        ("\\n{3,}", "\n\n")
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    internal static func from(_ markdown: String) -> String {
        var text = markdown
        if let match = references.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range, in: text) {
            text = String(text[..<range.lowerBound])
        }
        for (expression, replacement) in replacements {
            text = expression.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                       withTemplate: replacement)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
