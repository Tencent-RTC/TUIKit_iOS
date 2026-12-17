import TUIChatKit
import AtomicXCore
import UIKit

internal enum DemoPageConfigs {

    internal static func makeConversationsConfig() -> ConversationActionConfig {
        var config = ConversationActionConfig()
        config.isSupportDelete = nil
        config.isSupportMute = nil
        config.isSupportPin = nil
        config.isSupportMarkUnread = nil
        config.isSupportClearHistory = nil
        config.actionCustomizer = nil
        return config
    }

    internal static func makeContactsConfig() -> ContactListConfig {
        var config = ContactListConfig()
        config.showNewContacts = true
        config.showGroupApplications = true
        config.showMyGroups = true
        config.showBlacklist = true
        config.showSearchBar = true
        config.itemCustomizer = nil
        return config
    }

    internal static func makeMessageListConfig() -> ChatMessageListConfig {
        var config = ChatMessageListConfig()
        config.isShowLeftAvatar = nil
        config.isShowRightAvatar = true
        config.isShowLeftNickname = nil
        config.isShowRightNickname = nil
        config.isSupportTranslate = nil
        config.isSupportConvertToText = nil
        config.streamingMaxCharactersPerSecond = nil
        config.actionCustomizer = nil
        config.enableChatbotReplyPlaceholder = false
        return config
    }

    internal static func makeMessageInputConfig(conversationID: String) -> ChatMessageInputConfig {
        var config = ChatMessageInputConfig()
        config.enableReadReceipt = nil
        config.enableRealtimeVoiceToText = nil
        config.realtimeVoiceToTextLanguage = nil
        config.enableVoiceprintDenoise = nil
        config.isShowAudioCall = nil
        config.isShowVideoCall = nil
        config.enableSendRecordedVoice = true
        let enableReadReceipt = config.enableReadReceipt ?? AppBuilderConfig.shared.enableReadReceipt
        config.actionCustomizer = { editor in
            editor.add(CustomLinkMessageManager.makeMenuAction(conversationID: conversationID, enableReadReceipt: enableReadReceipt))
        }
        return config
    }

    internal static func makeContactSettingsConfig() -> C2CChatSettingConfig {
        let config = C2CChatSettingConfig(isShowHeader: nil)
        config.isShowHeader = true
        config.isShowRemark = true
        config.isShowDoNotDisturb = true
        config.isShowPin = true
        config.isShowChatBackground = true
        config.isShowSendMessage = true
        config.isShowVoiceCall = true
        config.isShowVideoCall = true
        config.isShowBlacklist = true
        config.isShowClearHistory = true
        config.isShowDeleteFriend = true
        config.itemCustomizer = nil
        return config
    }

    internal static func makeGroupSettingsConfig() -> GroupChatSettingConfig {
        let config = GroupChatSettingConfig(isShowHeader: nil)
        config.isShowHeader = true
        config.isShowMemberPreview = true
        config.isShowNotice = true
        config.isShowManagement = true
        config.isShowGroupType = true
        config.isShowJoinMethod = true
        config.isShowInviteMethod = true
        config.isShowAlias = true
        config.isShowDoNotDisturb = true
        config.isShowPin = true
        config.isShowChatBackground = true
        config.isShowTransferOwner = true
        config.isShowClearHistory = true
        config.isShowDeleteAndQuit = true
        config.isShowDismiss = true
        #if BUILDAPPSTORE
        config.itemCustomizer = { editor in
            editor.addCustomRow(DemoReportSettingRow(), after: .actions)
        }
        #else
        config.itemCustomizer = nil
        #endif
        return config
    }


}

#if BUILDAPPSTORE
private final class DemoReportSettingRow: UIControl {
    private static let reportURL = "https://cloud.tencent.com/act/event/report-platform"

    private let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(titleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: TUIChatKitTheme.metrics.settingCellH),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 15),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -15)
        ])
        backgroundColor = TUIChatKitTheme.colors.listColorDefault
        titleLabel.font = TUIChatKitTheme.fonts.fontBody
        titleLabel.textColor = TUIChatKitTheme.colors.textColorError
        titleLabel.text = LocalizedDemoString("ReportGroup")
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap() {
        guard let url = URL(string: Self.reportURL) else { return }
        UIApplication.shared.open(url)
    }
}
#endif
