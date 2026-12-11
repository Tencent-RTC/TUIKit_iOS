import ObjectiveC
import UIKit

private final class RoomKitThemeBinding {
    var handlers: [String: () -> Void] = [:]
}

private final class RoomKitThemeRoot {
    weak var owner: AnyObject?
    weak var view: UIView?
    let applyTheme: () -> Void

    init(owner: AnyObject, view: UIView?, applyTheme: @escaping () -> Void) {
        self.owner = owner
        self.view = view
        self.applyTheme = applyTheme
    }
}

private var roomKitThemeBindingKey: UInt8 = 0

enum RoomKitThemeController {

    enum Mode {
        case system
        case light
        case dark
    }

    static let themeDidChangeNotification = Notification.Name("RoomKitThemeDidChange")

    private(set) static var mode: Mode = .system
    private static var roots: [ObjectIdentifier: RoomKitThemeRoot] = [:]
    private static var isDispatching = false
    private static var isDispatchPending = false

    static var interfaceStyle: UIUserInterfaceStyle {
        switch mode {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    static func setMode(_ newMode: Mode) {
        guard mode != newMode else { return }
        mode = newMode
        dispatchThemeChanged()
        NotificationCenter.default.post(
            name: themeDidChangeNotification, object: nil, userInfo: ["interfaceStyle": interfaceStyle.rawValue])
    }

    static func apply(to view: UIView) {
        view.overrideUserInterfaceStyle = interfaceStyle
        var responder = view.next
        while let current = responder {
            if let controller = current as? UIViewController {
                controller.overrideUserInterfaceStyle = interfaceStyle
                return
            }
            responder = current.next
        }
    }

    static func apply(to controller: UIViewController) {
        controller.overrideUserInterfaceStyle = interfaceStyle
    }

    static func bind(_ view: UIView, key: String = "default", applyTheme: @escaping () -> Void) {
        let binding: RoomKitThemeBinding
        if let current = objc_getAssociatedObject(view, &roomKitThemeBindingKey) as? RoomKitThemeBinding {
            binding = current
        } else {
            binding = RoomKitThemeBinding()
            objc_setAssociatedObject(view, &roomKitThemeBindingKey, binding, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        binding.handlers[key] = applyTheme
    }

    static func register(_ view: UIView, applyTheme: @escaping () -> Void) {
        roots[ObjectIdentifier(view)] = RoomKitThemeRoot(owner: view, view: view, applyTheme: applyTheme)
    }

    static func register(_ controller: UIViewController, applyTheme: @escaping () -> Void) {
        roots[ObjectIdentifier(controller)] = RoomKitThemeRoot(
            owner: controller,
            view: controller.viewIfLoaded,
            applyTheme: applyTheme
        )
    }

    static func unregister(_ owner: AnyObject) {
        roots.removeValue(forKey: ObjectIdentifier(owner))
    }

    static func applyToHierarchy(_ root: UIView) {
        performUpdate(in: root) {
            var pending = [root]
            while let view = pending.popLast() {
                if view !== root, roots[ObjectIdentifier(view)]?.view === view { continue }
                let binding = objc_getAssociatedObject(view, &roomKitThemeBindingKey) as? RoomKitThemeBinding
                binding?.handlers.values.forEach { $0() }
                pending.append(contentsOf: view.subviews.reversed())
            }
        }
    }

    static func performUpdate(in view: UIView, update: () -> Void) {
        view.traitCollection.performAsCurrent(update)
    }

    static func performUpdate(in controller: UIViewController, update: () -> Void) {
        controller.view.traitCollection.performAsCurrent(update)
    }

    private static func dispatchThemeChanged() {
        guard !isDispatching else {
            isDispatchPending = true
            return
        }
        isDispatching = true
        repeat {
            isDispatchPending = false
            let currentRoots = roots
            currentRoots.forEach { key, root in
                guard root.owner != nil else {
                    roots.removeValue(forKey: key)
                    return
                }
                root.applyTheme()
            }
        } while isDispatchPending
        isDispatching = false
    }
}
