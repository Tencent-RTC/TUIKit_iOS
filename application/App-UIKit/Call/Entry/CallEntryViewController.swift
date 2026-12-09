import AtomicXCore
import SnapKit
import TUICallKit_Swift
import UIKit

final class CallEntryViewController: UIViewController {
    private let state = CallEntryState.shared
    private let entryView = CallEntryView()
    private let selection = CallEntrySelection()
    private lazy var contactController = EntryContactController(selection: selection)
    private var isCalling = false

    var isCallRequestPending: Bool { isCalling }

    override func viewDidLoad() {
        super.viewDidLoad()
        CallAccessNavigation.configure(self, title: CallAccessText.entryTitle)
        view.backgroundColor = CallAccessTheme.pageBackground
        view.addSubview(entryView)
        entryView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        entryView.bind(controller: contactController)
        entryView.onMoreSettingsTap = { [weak self] in
            self?.navigationController?.pushViewController(CallSettingsViewController(), animated: true)
        }
        entryView.onStartCallTap = { [weak self] in self?.startCall() }
        contactController.onFeedback = { feedback, detail in
            let message: String
            switch feedback {
            case .emptyQuery: message = CallAccessText.searchNeedQuery
            case .selfUser: message = CallAccessText.callSelfOnly
            case .notRegistered: message = CallAccessText.searchUnregistered
            case .networkFailed: message = CallAccessText.searchNetworkFailed
            case .limit: message = CallAccessText.callTooMany
            case .partialUnregistered: message = String(format: CallAccessText.searchIDsUnregistered, detail)
            }
            CallAccessToast.show(message)
        }
        contactController.start()
        applyFacadeSettings()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        navigationController?.navigationBar.tintColor = CallAccessTheme.brand
        entryView.reloadFromState()
    }

    deinit {
        contactController.close()
    }

    private func applyFacadeSettings() {
        let facade = TUICallKit.createInstance()
        facade.enableMuteMode(enable: state.muteModeEnabled)
        facade.enableIncomingBanner(enable: state.bannerOn)
        facade.enableFloatWindow(enable: state.showFloatButton)
        facade.enableVirtualBackground(enable: state.blurBackgroundOn)
        facade.enableAITranscriber(enable: state.captionOn)
    }

    private func startCall() {
        guard !isCalling else { return }
        view.endEditing(true)
        let calleeIDs = selection.userIDs
        guard !calleeIDs.isEmpty else {
            CallAccessToast.show(CallAccessText.callEmptyCallee)
            return
        }
        guard !calleeIDs.contains(where: contactController.isSelf) else {
            CallAccessToast.show(CallAccessText.callSelfOnly)
            return
        }
        if selection.media == .video {
            DeviceStore.shared.updateVideoQuality(selection.resolution.videoQuality, orientation: .portrait)
        }

        var params = CallParams()
        params.roomId = state.roomID
        params.timeout = state.timeoutSeconds
        params.userData = state.extendedInfo

        applyFacadeSettings()
        isCalling = true
        entryView.setCallButtonEnabled(false)
        let media: CallMediaType = selection.media == .video ? .video : .audio
        TUICallKit.createInstance().calls(userIdList: calleeIDs, mediaType: media, params: params) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isCalling = false
                self.entryView.setCallButtonEnabled(true)
                switch result {
                case .success:
                    CallAccessToast.show(CallAccessText.callCalling)
                case .failure(let error):
                    if error.code == -1101 || error.code == -1102 { return }
                    CallAccessToast.show(String(format: CallAccessText.callFailed, "\(error.code) \(error.message)"))
                }
            }
        }
    }
}
