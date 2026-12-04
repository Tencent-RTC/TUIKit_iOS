import UIKit

public final class RoomScheduleAttendeesViewController: UIViewController, RouterContext {

    private let rootView: RoomScheduleAttendeesView

    public init(roomID: String) {
        rootView = RoomScheduleAttendeesView(roomID: roomID)
        super.init(nibName: nil, bundle: nil)
        rootView.routerContext = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func loadView() { view = rootView }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
    }

    public override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    public override var shouldAutorotate: Bool { false }
}
