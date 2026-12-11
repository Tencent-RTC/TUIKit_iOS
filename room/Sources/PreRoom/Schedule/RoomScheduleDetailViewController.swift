import AtomicXCore
import Combine
import SnapKit
import UIKit

public final class RoomScheduleDetailViewController: UIViewController, RouterContext {

    private let rootView: RoomScheduleDetailView

    public init(roomID: String, roomInfo: RoomInfo? = nil) {
        rootView = RoomScheduleDetailView(roomID: roomID, roomInfo: roomInfo)
        super.init(nibName: nil, bundle: nil)
        rootView.routerContext = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func loadView() {
        view = rootView
        RoomKitThemeController.apply(to: self)
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        rootView.reload()
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        rootView.closeMenu()
    }

    public override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    public override var shouldAutorotate: Bool { false }
}
