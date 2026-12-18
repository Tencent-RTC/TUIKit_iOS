import AtomicXCore
import SnapKit
import UIKit

internal final class AIAssistantPageImpl: PageImplementation {
    private static let headerHeight = MetricsScheme.navBarH

    private static let headerHorizontalInset: CGFloat = 16

    private static let titleMaxWidth: CGFloat = 180

    private static let dropdownSize: CGFloat = 16

    private static let dropdownLeadingGap: CGFloat = 2

    private static let callButtonSize: CGFloat = 22

    private static let headerTrailingGap: CGFloat = 8

    private static let dividerHeight: CGFloat = 0.5

    private static let bubbleMaxWidthRatio: CGFloat = 0.9

    /// 转人工按钮发出的文本，服务端按这句识别转接意图。
    private static let transferToHumanText = "转人工"

    private static let emptyHorizontalPadding: CGFloat = 32

    private static let emptyVerticalPadding: CGFloat = 48

    private let headerView = UIView()

    private let titleRow = UIControl()

    private let titleLabel = UILabel()

    private let dropdownImageView = UIImageView()

    private let callButton: ExpandedHitButton = {
        let button = ExpandedHitButton(type: .system)
        button.hitAreaExpansion = 12
        return button
    }()

    private let divider = UIView()

    private let emptyLabel = UILabel()

    private let contentContainer = UIView()

    private var agents: [AIAssistantAgent] = []

    private var selectedAgent: AIAssistantAgent?

    private var boundConversationID: String?

    private var fetchGeneration = 0

    private var needsRefreshOnAppearance = false

    private weak var chatPage: ChatPage?

    private var agentLoader: AIAssistantAgentLoader?
    private let config: AIAssistantPageConfig
    private var trialPrompt: AIAssistantTrialPrompt?
    private var quickQuestionsView: AIAssistantQuickQuestionsView?
    private let voiceBackButton = UIButton(type: .system)
    private var titleCallSpacingConstraint: Constraint?

    private var showsCallButton: Bool { trialPrompt?.showCallButton != false }

    internal init(config: AIAssistantPageConfig) {
        self.config = config
        super.init()
    }

    internal func setup(agentLoader: AIAssistantAgentLoader, trialPrompt: AIAssistantTrialPrompt?) {
        self.trialPrompt = trialPrompt
        self.agentLoader = agentLoader
        fetchGeneration += 1
        if isViewLoaded { setupTrialPrompt(); reloadAgents() }
    }

    internal func onPageVisible() {
        if isViewLoaded { reloadAgents() }
    }

    internal func viewWillAppear() {
        if needsRefreshOnAppearance { reloadAgents() }
    }

    internal func viewDidDisappear() {
        fetchGeneration += 1
        needsRefreshOnAppearance = true
    }

    internal func viewDidLoad() {
        constructViewHierarchy()
        activateConstraints()
        bindInteraction()
        setupViewStyle()
        setupTrialPrompt()
        reloadAgents()
    }

    private func setupTrialPrompt() {
        updateCallButtonVisibility()
        updateTitlePickerAvailability()
        voiceBackButton.removeTarget(self, action: #selector(handleVoiceBack), for: .touchUpInside)
        voiceBackButton.removeFromSuperview()
        guard let prompt = trialPrompt, let backLabel = prompt.backLabel, prompt.onBack != nil else { return }
        headerView.addSubview(voiceBackButton)
        voiceBackButton.setTitle(backLabel, for: .normal)
        voiceBackButton.setTitleColor(TUIChatKitTheme.colors.textColorPrimary, for: .normal)
        voiceBackButton.addTarget(self, action: #selector(handleVoiceBack), for: .touchUpInside)
        voiceBackButton.snp.remakeConstraints {
            $0.leading.equalToSuperview().inset(Self.headerHorizontalInset)
            $0.centerY.equalTo(headerView.snp.bottom).offset(-Self.headerHeight / 2)
        }
        titleRow.snp.makeConstraints { $0.leading.greaterThanOrEqualTo(voiceBackButton.snp.trailing).offset(Self.headerHorizontalInset) }
    }

    private func updateCallButtonVisibility() {
        callButton.isHidden = selectedAgent == nil || !showsCallButton
        // 右侧动作行始终存在，标题右边界一直贴着它，避免「人工」压到标题
        titleCallSpacingConstraint?.activate()
    }

    private func updateTitlePickerAvailability() {
        let canSwitch = agents.count > 1 || trialPrompt?.onTitleClick != nil
        dropdownImageView.isHidden = !canSwitch
        titleRow.isEnabled = canSwitch
    }

    @objc private func handleVoiceBack() { trialPrompt?.onBack?() }

    internal var canStartVoiceCall: Bool { selectedAgent != nil }

    internal func startVoiceCall() {
        guard let agent = selectedAgent, owner?.presentedViewController == nil else { return }
        let call = AICallViewController(robotUserID: agent.imUserId, config: config.callConfig,
                                       uiOptions: trialPrompt?.callUiOptionsForAgent?(agent))
        call.onCallEnded = trialPrompt?.onCallEnded
        present(call, animated: true)
    }

    private func decorateChatPage(_ page: ChatPage, agent: AIAssistantAgent) {
        page.topBannerView = trialPrompt?.headerBanner?.isHidden == false ? trialPrompt?.headerBanner : nil
        if quickQuestionsView == nil {
            quickQuestionsView = AIAssistantQuickQuestionsView { [weak self] text in
                self?.sendQuickQuestion(text)
            }
        }
        updateQuickQuestionsStrip(page: page, agent: agent)
    }

    /// 快捷回复取当前助手的前几条，固定在输入框上方；助手没配置问题时整条摘掉。
    private func updateQuickQuestionsStrip(page: ChatPage? = nil, agent: AIAssistantAgent? = nil) {
        guard let target = page ?? chatPage, let currentAgent = agent ?? selectedAgent else { return }
        let all = trialPrompt?.quickQuestionsForAgent?(currentAgent) ?? []
        let visible = Array(all.prefix(AIAssistantQuickQuestionsView.maxQuestions))
        if visible.isEmpty {
            if target.inputTopAccessoryView === quickQuestionsView {
                target.inputTopAccessoryView = nil
            }
            quickQuestionsView?.update(questions: [])
            return
        }
        quickQuestionsView?.update(questions: visible)
        if target.inputTopAccessoryView !== quickQuestionsView, let strip = quickQuestionsView {
            target.inputTopAccessoryView = strip
        }
    }

    private func sendQuickQuestion(_ text: String) {
        guard let agent = selectedAgent, boundConversationID == agent.conversationID else { return }
        MessageInputStore.create(conversationID: agent.conversationID).sendMessage(
            payload: .text(TextSendMessagePayload(text: text)), option: nil
        ) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    AIAssistantUsageReporter.reportSendMessageOnce()
                case .failure:
                    WindowToastManager.shared.info(LocalizedChatString("AICallSendFailed"))
                }
            }
        }
    }

    private func constructViewHierarchy() {
        view.addSubview(headerView)
        headerView.addSubview(titleRow)
        titleRow.addSubview(titleLabel)
        titleRow.addSubview(dropdownImageView)
        headerView.addSubview(callButton)
        view.addSubview(divider)
        view.addSubview(contentContainer)
        view.addSubview(emptyLabel)
    }

    private func activateConstraints() {
        headerView.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.bottom.equalTo(view.safeAreaLayoutGuide.snp.top).offset(Self.headerHeight)
        }
        titleRow.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.centerY.equalTo(headerView.snp.bottom).offset(-Self.headerHeight / 2)
            make.leading.greaterThanOrEqualToSuperview().offset(Self.headerHorizontalInset)
            make.trailing.lessThanOrEqualToSuperview().offset(-Self.headerHorizontalInset)
            titleCallSpacingConstraint = make.trailing.lessThanOrEqualTo(callButton.snp.leading)
                .offset(-Self.headerHorizontalInset).constraint
            make.height.equalTo(Self.headerHeight)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview()
            make.top.bottom.equalToSuperview()
            make.width.lessThanOrEqualTo(Self.titleMaxWidth)
        }
        dropdownImageView.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel.snp.trailing).offset(Self.dropdownLeadingGap)
            make.trailing.equalToSuperview()
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.dropdownSize)
        }
        callButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.headerHorizontalInset)
            make.centerY.equalTo(headerView.snp.bottom).offset(-Self.headerHeight / 2)
            make.width.height.equalTo(Self.callButtonSize)
        }
        divider.snp.makeConstraints { make in
            make.top.equalTo(headerView.snp.bottom)
            make.leading.trailing.equalToSuperview()
            make.height.equalTo(Self.dividerHeight)
        }
        contentContainer.snp.makeConstraints { make in
            make.top.equalTo(divider.snp.bottom)
            make.leading.trailing.bottom.equalToSuperview()
        }
        emptyLabel.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview().offset(Self.emptyHorizontalPadding)
            make.trailing.lessThanOrEqualToSuperview().offset(-Self.emptyHorizontalPadding)
        }
    }

    private func bindInteraction() {
        titleRow.addTarget(self, action: #selector(handleTitleRowTapped), for: .touchUpInside)
        callButton.addTarget(self, action: #selector(handleCallTapped), for: .touchUpInside)
        titleRow.isEnabled = false
        titleRow.accessibilityLabel = LocalizedChatString("AISelectAgent")
        callButton.accessibilityLabel = LocalizedChatString("AICallButton")
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        view.backgroundColor = colors.bgColorDefault
        headerView.backgroundColor = colors.bgColorDefault
        divider.backgroundColor = colors.strokeColorPrimary

        titleLabel.text = LocalizedChatString("AIPageTitle")
        titleLabel.font = FontScheme.fontNavTitle
        titleLabel.textColor = colors.textColorPrimary
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail

        dropdownImageView.image = AtomicXChatResources.image(named: "ai_title_dropdown")?.withRenderingMode(.alwaysTemplate)
        dropdownImageView.tintColor = colors.textColorPrimary
        dropdownImageView.isHidden = true

        callButton.setImage(AtomicXChatResources.image(named: "ai_call")?.withRenderingMode(.alwaysTemplate), for: .normal)
        callButton.tintColor = colors.textColorPrimary
        callButton.isHidden = true

        emptyLabel.text = LocalizedChatString("AIAgentsEmpty")
        emptyLabel.font = FontScheme.fontAction
        emptyLabel.textColor = colors.textColorSecondary
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
    }

    private func reloadAgents() {
        needsRefreshOnAppearance = false
        fetchGeneration += 1
        let generation = fetchGeneration
        guard let agentLoader else {
            onAgentsLoaded([])
            return
        }
        agentLoader.load { [weak self] agents in
            DispatchQueue.main.async {
                guard let self, generation == self.fetchGeneration else { return }
                self.onAgentsLoaded(agents)
            }
        }
    }

    private func onAgentsLoaded(_ agents: [AIAssistantAgent]) {
        self.agents = agents
        if agents.isEmpty {
            trialPrompt?.onAgentChanged?(nil)
            selectedAgent = nil
            boundConversationID = nil
            removeChatPage()
            titleLabel.text = LocalizedChatString("AIPageTitle")
            updateTitlePickerAvailability()
            updateCallButtonVisibility()
            contentContainer.isHidden = true
            emptyLabel.isHidden = false
            updateQuickQuestionsStrip()
            return
        }
        emptyLabel.isHidden = true
        contentContainer.isHidden = false
        let currentID = selectedAgent?.id
        let next = agents.first { $0.id == currentID } ?? agents[0]
        bindAgent(next)
    }

    private func bindAgent(_ agent: AIAssistantAgent) {
        selectedAgent = agent
        trialPrompt?.onAgentChanged?(agent)
        titleLabel.text = agent.displayName
        updateTitlePickerAvailability()
        updateCallButtonVisibility()
        if boundConversationID == agent.conversationID, let chatPage {
            decorateChatPage(chatPage, agent: agent)
            return
        }
        let generation = fetchGeneration
        AgentWelcomeInserter.insertIfConversationEmpty(agent) { [weak self] in
            guard let self, generation == self.fetchGeneration,
                  self.selectedAgent?.id == agent.id,
                  self.selectedAgent?.conversationID == agent.conversationID else { return }
            self.embedChatPage(for: agent)
            self.boundConversationID = agent.conversationID
        }
    }

    private func removeChatPage() {
        guard let existing = chatPage else { return }
        existing.willMove(toParent: nil)
        existing.view.removeFromSuperview()
        existing.removeFromParent()
        chatPage = nil
    }

    private func embedChatPage(for agent: AIAssistantAgent) {
        guard let owner else { return }
        removeChatPage()
        var conversation = ConversationInfo(conversationID: agent.conversationID)
        conversation.type = .c2c
        conversation.title = agent.displayName
        var listConfig = ChatMessageListConfig(
            isShowLeftAvatar: false,
            isShowRightAvatar: false,
            bubbleMaxWidthRatio: Self.bubbleMaxWidthRatio,
            enableChatbotReplyPlaceholder: config.enableChatbotReplyPlaceholder,
            streamingMaxCharactersPerSecond: config.streamingMaxCharactersPerSecond
        )
        listConfig.addMessageExclusion { message in
            RobotControlMessages.isControlMessage(message)
        }
        let inputConfig = ChatMessageInputConfig(
            isShowMore: false,
            isShowEmoji: false,
            isShowVideoCall: false,
            isShowAudioCall: false,
            enableRealtimeVoiceToText: config.enableRealtimeVoiceToText,
            enableSendRecordedVoice: config.enableSendRecordedVoice
        )
        let page = ChatPage(
            conversation: conversation,
            messageListConfig: listConfig,
            messageInputConfig: inputConfig,
            isShowMoreButton: false,
            showsNavigationBar: false
        )
        owner.addChild(page)
        contentContainer.addSubview(page.view)
        page.view.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        page.didMove(toParent: owner)
        chatPage = page
        decorateChatPage(page, agent: agent)
    }

    @objc private func handleTitleRowTapped() {
        if let onTitleClick = trialPrompt?.onTitleClick {
            onTitleClick(titleRow)
        } else {
            showAgentPicker()
        }
    }

    @objc private func handleCallTapped() {
        guard showsCallButton, selectedAgent != nil else { return }
        if let onCallRequested = trialPrompt?.onCallRequested { onCallRequested() } else { startVoiceCall() }
    }

    private func showAgentPicker() {
        guard agents.count > 1 else { return }
        let options = agents.map { BottomOptionSheetPanel.Option(title: $0.displayName) }
        let sheet = BottomOptionSheetPanel(options: options, headerMessage: LocalizedChatString("AISelectAgent")) { [weak self] index in
            guard let self = self, self.agents.indices.contains(index) else { return }
            self.bindAgent(self.agents[index])
        }
        sheet.modalPresentationStyle = .overFullScreen
        present(sheet, animated: false)
    }
}
