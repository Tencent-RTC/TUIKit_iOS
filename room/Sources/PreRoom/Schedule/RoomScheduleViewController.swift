import AtomicXCore
import UIKit

public final class RoomScheduleViewController: UIViewController, RouterContext {

    private let roomID: String
    private let isEditMode: Bool
    private let defaultRoomName: String?
    public var onCreated: ((String) -> Void)?
    public var isShowDetailPage = true
    private lazy var rootView = RoomScheduleView(roomID: roomID, isEditMode: isEditMode, presetRoomName: defaultRoomName)

    public init(roomID: String = "", isEditMode: Bool = false, defaultRoomName: String? = nil) {
        self.roomID = roomID
        self.isEditMode = isEditMode
        self.defaultRoomName = defaultRoomName
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func loadView() {
        rootView.routerContext = self
        rootView.onCreated = { [weak self] roomID in self?.onCreated?(roomID) }
        rootView.isShowDetailPage = isShowDetailPage
        view = rootView
        RoomKitThemeController.apply(to: self)
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
    }

    public override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    public override var shouldAutorotate: Bool { false }
}
