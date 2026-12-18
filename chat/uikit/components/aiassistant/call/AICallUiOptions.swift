import Foundation

public struct AICallUiOptions {
    public var auroraStyle: Bool
    public var plainTranscript: Bool
    public var sampleHints: [String]
    public var showButtonLabels: Bool
    public var showCallTimer: Bool

    public init(auroraStyle: Bool = false, plainTranscript: Bool = false, sampleHints: [String] = [],
                showButtonLabels: Bool = false, showCallTimer: Bool = false) {
        self.auroraStyle = auroraStyle
        self.plainTranscript = plainTranscript
        self.sampleHints = sampleHints
        self.showButtonLabels = showButtonLabels
        self.showCallTimer = showCallTimer
    }
}
