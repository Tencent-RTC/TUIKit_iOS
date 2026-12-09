//
//  AppNavigationController.swift
//  App-UIKit
//
//  Created by yukiwwwang on 2025/8/11.
//

import UIKit

class AppNavigationController: UINavigationController {
    override init(rootViewController: UIViewController) {
        super.init(rootViewController: rootViewController)
    }
    
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        guard let supportedInterfaceOrientations =
                topViewController?.supportedInterfaceOrientations as? UIInterfaceOrientationMask
        else { return .portrait }
        return supportedInterfaceOrientations
    }
    override var shouldAutorotate: Bool {
        guard let shouldAutorotate = topViewController?.shouldAutorotate else { return false }
        return shouldAutorotate
    }
}

final class InteractivePopGestureLock {
    private var states: [(gesture: UIGestureRecognizer, isEnabled: Bool)] = []

    func lock(_ navigationController: UINavigationController?) {
        guard let navigationController else { return }
        var gestures = [navigationController.interactivePopGestureRecognizer]
        if #available(iOS 26.0, *) { gestures.append(navigationController.interactiveContentPopGestureRecognizer) }
        for gesture in gestures.compactMap({ $0 }) {
            if !states.contains(where: { $0.gesture === gesture }) { states.append((gesture, gesture.isEnabled)) }
            gesture.isEnabled = false
        }
    }

    func unlock() {
        for state in states { state.gesture.isEnabled = state.isEnabled }
        states.removeAll()
    }
}
