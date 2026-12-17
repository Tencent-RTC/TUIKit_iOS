import Foundation

enum AICallBargeIn {
    private static let minimumEchoLength = 2

    private static let punctuation = CharacterSet(charactersIn: "，。、；：？！,“”‘’\"'（）()[]【】…—-,:;?!.")

    static func significantCharCount(_ text: String) -> Int {
        text.reduce(0) { count, ch in
            if ch.isLetter || ch.isNumber || ("\u{4e00}" ... "\u{9fff}").contains(ch) {
                return count + 1
            }
            return count
        }
    }

    static func normalize(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for ch in text {
            if ch.isWhitespace || punctuation.contains(ch) { continue }
            result.append(ch)
        }
        return result
    }

    static func looksLikeTtsEcho(_ asrText: String, llmText: String) -> Bool {
        let asr = normalize(asrText)
        let llm = normalize(llmText)
        if asr.count < minimumEchoLength || llm.isEmpty { return false }
        return llm.contains(asr)
    }

    static func shouldBargeIn(asrText: String, llmText: String, minChars: Int) -> Bool {
        if significantCharCount(asrText) < minChars { return false }
        if looksLikeTtsEcho(asrText, llmText: llmText) { return false }
        return true
    }
}

private extension CharacterSet {
    func contains(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { contains($0) }
    }
}
