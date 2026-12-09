import AtomicXCore
import SnapKit
import UIKit

final class FloatWindowViewController: UIViewController {

    var onTap: (() -> Void)?
    var onPan: ((UIPanGestureRecognizer) -> Void)?
    var onSizeTransition: (() -> Void)?

    private let coreView = CallCoreView(frame: .zero)
    private let gestureView = UIView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.layer.cornerRadius = 12
        view.layer.masksToBounds = true
        gestureView.backgroundColor = .clear
        [coreView, gestureView].forEach { subview in
            view.addSubview(subview)
            subview.snp.makeConstraints { $0.edges.equalToSuperview() }
        }
        coreView.setLayoutTemplate(.pip)
        gestureView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
        gestureView.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:))))
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.onSizeTransition?() }
    }

    @objc private func handleTap() {
        onTap?()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        onPan?(gesture)
    }
}
