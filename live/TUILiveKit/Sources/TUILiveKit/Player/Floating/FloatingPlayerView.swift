import AtomicXCore
import SnapKit
import UIKit

@MainActor final class FloatingWindow: UIWindow {}

@MainActor final class FloatingPlayerView: UIView {
    let coreView = AtomicLiveView(viewType: AtomicLiveViewType.playView)
    private let closeButton = UIButton(type: .custom)
    private var dragStartOrigin: CGPoint = .zero
    var onClose: (() -> Void)?
    var onTap: (() -> Void)?
    var onDrag: ((CGPoint) -> Void)?

    init(liveID: String) {
        super.init(frame: .zero)
        backgroundColor = .black
        layer.cornerRadius = 12
        layer.masksToBounds = true
        coreView.setLiveID(liveID)
        addSubview(coreView)
        coreView.snp.makeConstraints { $0.edges.equalToSuperview() }
        closeButton.setImage(LiveKitResources.image(named: "livekit_living_close"), for: .normal)
        closeButton.imageView?.contentMode = .center
        closeButton.backgroundColor = UIColor(red: 0.039, green: 0.047, blue: 0.071, alpha: 0.22)
        closeButton.layer.cornerRadius = 11
        closeButton.layer.masksToBounds = true
        closeButton.layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
        closeButton.layer.borderWidth = 1
        closeButton.accessibilityLabel = LiveKitResources.localizedString("tuilivekit.player.close_room")
        closeButton.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
        addSubview(closeButton)
        closeButton.snp.makeConstraints { make in
            make.top.trailing.equalToSuperview().inset(6)
            make.width.height.equalTo(22)
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func handleTap() { onTap?() }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let window else { return }
        let translation = gesture.translation(in: window)
        switch gesture.state {
        case .began: dragStartOrigin = window.frame.origin
        case .changed: onDrag?(CGPoint(x: translation.x, y: translation.y))
        default: dragStartOrigin = .zero
        }
        gesture.setTranslation(.zero, in: window)
    }
}

@MainActor extension FloatingPlayerView: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }
}
