import Foundation
import UIKit

/// Physical interface orientation of the audience player. `.landscape` rotates
/// the window scene, so the system lays out every view again, including the video view.
enum PlayerOrientation {
    case portrait
    case landscape
}


@MainActor protocol LandscapeOrientationHosting: AnyObject {
    var playerInterfaceOrientationMask: UIInterfaceOrientationMask { get set }
}

/// Applies the physical interface orientation of the host window scene.
@MainActor enum LandscapeManager {
    static func apply(_ orientation: PlayerOrientation, from sourceView: UIView) {
        guard let scene = sourceView.window?.windowScene else { return }
        let mask: UIInterfaceOrientationMask = orientation == .landscape ? .landscape : .portrait
        var responder: UIResponder? = sourceView
        var controller: UIViewController?
        while let current = responder {
            if let hostingController = current as? UIViewController {
                controller = controller ?? hostingController
                if let host = hostingController as? LandscapeOrientationHosting {
                    host.playerInterfaceOrientationMask = mask
                    controller = hostingController
                    break
                }
            }
            responder = current.next
        }
        if #available(iOS 16.0, *) {
            controller?.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller?.navigationController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
                LiveKitLog.info("[PlayerOrientation] geometry update failed: \(error.localizedDescription)")
            }
        } else {
            let raw = orientation == .landscape
                ? UIInterfaceOrientation.landscapeLeft.rawValue
                : UIInterfaceOrientation.portrait.rawValue
            UIDevice.current.setValue(raw, forKey: "orientation")
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}
