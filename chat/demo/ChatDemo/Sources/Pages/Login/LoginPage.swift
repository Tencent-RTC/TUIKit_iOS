import AtomicXCore
import TUIChatKit
#if DEMO_LEGACY_TUICALLKIT
import RTCRoomEngine
#endif
import SnapKit
import TUICallKit_Swift
import UIKit

final class DemoLoginManager {
    static let shared = DemoLoginManager()

    private(set) var currentUserID = ""
    private(set) var currentSDKAppID: Int32 = 0
    private(set) var currentUserSig = ""
    private var hasPendingCallKitUISetup = false
    private var isAutoLoggingIn = false
    private var autoLoginCompletions: [(Bool) -> Void] = []

    func login(sdkAppID: Int32, userID: String, userSig: String, completion: @escaping (Bool, String?) -> Void) {
        LoginStore.shared.login(sdkAppID: sdkAppID, userID: userID, userSig: userSig) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    self?.currentUserID = userID
                    self?.currentSDKAppID = sdkAppID
                    self?.currentUserSig = userSig
                    self?.initCallEngine(sdkAppID: sdkAppID, userID: userID, userSig: userSig)
                    CustomerServiceManager.initAndStart(sdkAppID: sdkAppID, userID: userID, userSig: userSig)
                    completion(true, nil)
                case .failure(let error):
                    completion(false, "\(LocalizedDemoString("LoginFailed")): \(error.code), \(error.message)")
                }
            }
        }
    }

    func ensureCallEngineInitializedIfNeeded() {
        guard hasPendingCallKitUISetup,
              LoginStore.shared.state.value.loginStatus == .logined else { return }
        hasPendingCallKitUISetup = false
        setupCallKitUI()
    }

    func autoLoginIfNeeded(completion: ((Bool) -> Void)? = nil) {
        if LoginStore.shared.state.value.loginStatus == .logined {
            completion?(true)
            return
        }
        if let completion = completion {
            autoLoginCompletions.append(completion)
        }
        guard !isAutoLoggingIn else { return }

        let type = UserDefaults.standard.string(forKey: LoginPersist.loginType) ?? ""
        let userID = UserDefaults.standard.string(forKey: LoginPersist.loginUser) ?? ""


        if type == LoginPersist.loginTypeLocal, !userID.isEmpty, let appID = Int32(exactly: SDKAPPID) {
            isAutoLoggingIn = true
            let userSig = GenerateTestUserSig.genTestUserSig(userID: userID)
            login(sdkAppID: appID, userID: userID, userSig: userSig) { [weak self] success, _ in
                self?.finishAutoLogin(success: success)
            }
            return
        }

        finishAutoLogin(success: false)
    }

    private func finishAutoLogin(success: Bool) {
        isAutoLoggingIn = false
        let callbacks = autoLoginCompletions
        autoLoginCompletions.removeAll()
        callbacks.forEach { $0(success) }
    }

    private func initCallEngine(sdkAppID: Int32, userID: String, userSig: String) {
        #if DEMO_LEGACY_TUICALLKIT
        TUICallEngine.createInstance().`init`(sdkAppID, userId: userID, userSig: userSig) {
            TUICallEngine.createInstance().enableMultiDeviceAbility(enable: true) {
            } fail: { code, message in
                print("[Login] enableMultiDeviceAbility failed: \(code), \(message ?? "")")
            }
            TUICallKit.createInstance().enableIncomingBanner(enable: true)
        } fail: { code, message in
            print("[Login] initCallEngine failed: \(code), \(message ?? "")")
        }
        #else
        if UIApplication.shared.connectedScenes.contains(where: { $0 is UIWindowScene }) {
            hasPendingCallKitUISetup = false
            setupCallKitUI()
        } else {
            hasPendingCallKitUISetup = true
        }
        let request: [String: Any] = [
            "api": "enableMultiDeviceAbility",
            "params": ["enabled": true]
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: request)
            guard let jsonString = String(data: data, encoding: .utf8) else { return }
            CallStore.shared.callExperimentalAPI(jsonStr: jsonString) { code, _, _ in
                if code != 0 {
                    print("[Login] enableMultiDeviceAbility failed: \(code)")
                }
            }
        } catch {
            print("[Login] enableMultiDeviceAbility JSON serialization failed")
        }
        #endif
    }

    private func setupCallKitUI() {
        #if !DEMO_LEGACY_TUICALLKIT
        let callKit = TUICallKit.createInstance()
        callKit.enableIncomingBanner(enable: true)
        callKit.enableAITranscriber(enable: true)
        #endif
    }

    func logout(completion: @escaping (Bool) -> Void) {
        ChatRoomModule.prepareForLogout { [weak self] success in
            guard let self, success else { completion(false); return }
            self.finishLogout(completion: completion)
        }
    }

    private func finishLogout(completion: @escaping (Bool) -> Void) {
        hasPendingCallKitUISetup = false
        UserDefaults.standard.set("", forKey: LoginPersist.loginUser)
        UserDefaults.standard.set("", forKey: LoginPersist.loginType)
        LoginStore.shared.logout(completion: { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    self?.currentUserID = ""
                    self?.currentSDKAppID = 0
                    self?.currentUserSig = ""
                    completion(true)
                case .failure:
                    completion(false)
                }
            }
        })
    }



    private init() {
        if LoginStore.shared.state.value.loginStatus == .logined,
           let userInfo = LoginStore.shared.state.value.loginUserInfo {
            currentUserID = userInfo.userID
        }
    }
}

private enum LoginPersist {
    static let loginUser = "LoginUser"
    static let loginType = "LoginType"
    static let loginTypeLocal = "local"
}

final class AutoLoginViewController: UIViewController {
    static let didFailNotification = Notification.Name("DemoAutoLoginDidFailNotification")

    static var hasSavedCredentials: Bool {
        let type = UserDefaults.standard.string(forKey: LoginPersist.loginType) ?? ""
        let userID = UserDefaults.standard.string(forKey: LoginPersist.loginUser) ?? ""
        if type == LoginPersist.loginTypeLocal {
            return !userID.isEmpty
        }
        return false
    }

    private let loadingIndicator = UIActivityIndicatorView(style: .large)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = TUIChatKitTheme.colors.bgColorOperate
        view.addSubview(loadingIndicator)
        loadingIndicator.snp.makeConstraints { make in
            make.center.equalToSuperview()
        }
        loadingIndicator.startAnimating()
        performAutoLogin()
    }

    private func performAutoLogin() {
        DemoLoginManager.shared.autoLoginIfNeeded { [weak self] success in
            guard let self = self, !success else { return }
            self.handleFailure()
        }
    }

    private func handleFailure() {
        UserDefaults.standard.set("", forKey: LoginPersist.loginUser)
        UserDefaults.standard.set("", forKey: LoginPersist.loginType)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didFailNotification, object: nil)
        }
    }
}
