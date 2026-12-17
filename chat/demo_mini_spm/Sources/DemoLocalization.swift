import Foundation
import TUIChatKit

@inline(__always)
internal func LocalizedDemoString(_ key: String) -> String {
    DemoLocalization.localizedString(key, language: LanguageHelper.getCurrentLanguage())
        ?? LocalizedChatString(key)
}

internal enum DemoLocalization {
    private static let resourceBundle: Bundle? = {
        guard let url = Bundle.main.url(forResource: "DemoLocalizable", withExtension: "bundle") else { return nil }
        return Bundle(url: url)
    }()

    static func localizedString(_ key: String, language: String, bundle: Bundle? = resourceBundle) -> String? {
        guard let bundle else { return nil }
        let languages = language == "en" ? ["en"] : [language, "en"]
        for code in languages {
            guard let url = bundle.url(forResource: code, withExtension: "lproj"),
                  let localizedBundle = Bundle(url: url) else { continue }
            let missingValue = "\u{0}DemoLocalization.missing"
            let value = localizedBundle.localizedString(forKey: key, value: missingValue, table: "Localizable")
            if value != missingValue { return value }
        }
        return nil
    }
}
