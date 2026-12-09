import AtomicXCore
import Combine
import UIKit

/// G2 "more settings" page.
final class CallSettingsViewController: UIViewController {

    private let settingsView = CallSettingsView()
    private var cancellables = Set<AnyCancellable>()

    override func loadView() {
        view = settingsView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configureNavigationBar()
        observeProfile()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        .darkContent
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var shouldAutorotate: Bool { false }

    private func configureNavigationBar() {
        CallAccessNavigation.configure(self, title: CallAccessText.settingsTitle, backAction: #selector(handleBack))
    }

    @objc private func handleBack() {
        navigationController?.popViewController(animated: true)
    }

    private func observeProfile() {
        LoginStore.shared.state
            .subscribe()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] loginState in
                self?.settingsView.updateProfile(loginState.loginUserInfo)
            }
            .store(in: &cancellables)
    }
}
