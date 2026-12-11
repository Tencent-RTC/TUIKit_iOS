import AtomicXCore
import Foundation

final class CallEntryState {

    static let shared = CallEntryState()

    enum Media {
        case video
        case audio
    }

    enum Resolution: CaseIterable {
        case sd
        case hd
        case fhd

        var displayName: String {
            switch self {
            case .sd: CallAccessText.resolutionSD
            case .hd: CallAccessText.resolutionHD
            case .fhd: CallAccessText.resolutionFHD
            }
        }

        var videoQuality: VideoQuality {
            switch self {
            case .sd: .quality540P
            case .hd: .quality720P
            case .fhd: .quality1080P
            }
        }
    }

    var ringtone = ""

    var ringtoneLabel: String {
        ringtone.isEmpty ? CallAccessText.settingsRingtoneDefault : ringtone
    }

    static let builtinRingtoneName = "rain.mp3"
    var bannerOn = true
    var showFloatButton = true
    var blurBackgroundOn = true
    var captionOn = false

    var muteModeEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Keys.muteMode) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.muteMode) }
    }

    private enum Keys {
        static let muteMode = "callkit.access.muteMode"
    }

    var roomID = ""
    var timeoutSeconds = 30
    var extendedInfo = ""

    private static let idSeparators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",，;；、"))

    static func parseIDs(_ raw: String) -> [String] {
        let parts = raw.components(separatedBy: idSeparators)
        var seen = Set<String>()
        var list: [String] = []
        for part in parts {
            let id = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { continue }
            guard !seen.contains(id.lowercased()) else { continue }
            seen.insert(id.lowercased())
            list.append(id)
        }
        return list
    }

    static func containsSeparator(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).rangeOfCharacter(from: idSeparators) != nil
    }

    static let maxCalleeIDs = 8
}


final class CallEntrySelection {
    var userIDs: [String] = []
    var media: CallEntryState.Media = .video
    var resolution: CallEntryState.Resolution = .hd
}
