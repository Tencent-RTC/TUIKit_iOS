import UIKit

public struct AIAssistantTrialPrompt {
    public var backLabel: String?
    public var onBack: (() -> Void)?
    public var headerBanner: UIView?
    public var quickQuestionsForAgent: ((AIAssistantAgent) -> [String])?
    public var callUiOptionsForAgent: ((AIAssistantAgent) -> AICallUiOptions)?
    public var onCallRequested: (() -> Void)?
    public var onCallEnded: (() -> Void)?
    public var onAgentChanged: ((AIAssistantAgent?) -> Void)?
    public var showCallButton: Bool
    public var onTitleClick: ((UIView) -> Void)?

    public init(backLabel: String? = nil, onBack: (() -> Void)? = nil, headerBanner: UIView? = nil,
                quickQuestionsForAgent: ((AIAssistantAgent) -> [String])? = nil,
                callUiOptionsForAgent: ((AIAssistantAgent) -> AICallUiOptions)? = nil,
                onCallRequested: (() -> Void)? = nil, onCallEnded: (() -> Void)? = nil,
                onAgentChanged: ((AIAssistantAgent?) -> Void)? = nil,
                showCallButton: Bool = true, onTitleClick: ((UIView) -> Void)? = nil) {
        self.backLabel = backLabel
        self.onBack = onBack
        self.headerBanner = headerBanner
        self.quickQuestionsForAgent = quickQuestionsForAgent
        self.callUiOptionsForAgent = callUiOptionsForAgent
        self.onCallRequested = onCallRequested
        self.onCallEnded = onCallEnded
        self.onAgentChanged = onAgentChanged
        self.showCallButton = showCallButton
        self.onTitleClick = onTitleClick
    }
}
