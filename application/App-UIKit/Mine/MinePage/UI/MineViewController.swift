import SnapKit
//
//  MineViewController.swift
//  App-UIKit
//
//  Created by yukiwwwang on 2025/8/8.
//
import UIKit
import ImSDK_Plus
import AtomicXCore

@objc class MineViewController: UIViewController {
    private lazy var rootView: MineView = {
        let viewModel = MineViewModel()
        let view = MineView(viewModel: viewModel)
        view.delegate = self
        return view
    }()

    init() { super.init(nibName: nil, bundle: nil) }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor("EBEDF5")
        constructViewHierarchy()
        activateConstraints()
    }
    private func constructViewHierarchy() { view.addSubview(rootView) }
    private func activateConstraints() { rootView.snp.makeConstraints { make in make.edges.equalToSuperview() } }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        rootView.updateProfile()
    }
}

extension MineViewController: MineViewDelegate {
    func didTapSettingsOnMine() {
        let mineSettingsViewController = MineSettingsViewController()
        navigationController?.pushViewController(mineSettingsViewController, animated: true)
    }
    func didTapLogOnMine() {
        LogUploadManager.sharedInstance.startUpload(withSuccessHandler: nil) { debugPrint("Log upload canceled") }
    }
    func didRequestLogout() {
        let alertVC = UIAlertController(
            title: ("Are you sure you want to log out?").localized, message: nil, preferredStyle: .alert)
        let cancelAction = UIAlertAction(title: ("Cancel").localized, style: .cancel, handler: nil)
        let sureAction = UIAlertAction(title: ("Yes").localized, style: .default) { _ in
            UserDefaults.standard.removeObject(forKey: "UserIdKey")
            LoginStore.shared.logout { _ in
                DispatchQueue.main.async { (UIApplication.shared.delegate as? AppDelegate)?.showLoginViewController() }
            }
        }
        alertVC.addAction(cancelAction)
        alertVC.addAction(sureAction)
        present(alertVC, animated: true, completion: nil)
    }
}
