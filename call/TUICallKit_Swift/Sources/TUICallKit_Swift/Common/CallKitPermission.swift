import AVFoundation
import AtomicXCore
import UIKit

enum CallKitPermissionKind {
    case microphone
    case camera
}

final class CallKitPermission {

    static let shared = CallKitPermission()

    private var shownDialogs = Set<String>()
    private var requesting = false

    var isEnsuring: Bool { requesting }

    private var waiting: [(CallMediaType?, String, (Bool) -> Void)] = []

    private init() {}

    func ensure(mediaType: CallMediaType?, session: String, onBusy: (() -> Void)? = nil,
                completion: @escaping (Bool) -> Void) {
        guard !requesting else {
            if let onBusy {
                onBusy()
            } else {
                waiting.append((mediaType, session, completion))
            }
            return
        }
        var kinds: [CallKitPermissionKind] = [.microphone]
        if mediaType == .video { kinds.append(.camera) }
        requesting = true
        resolve(kinds, index: 0, missing: [], preDenied: []) { [weak self] missing, preDenied in
            guard let self else { return }
            self.requesting = false
            completion(missing.isEmpty)
            missing.forEach { kind in
                CallKitLog.warning("permission denied: \(kind) session=\(session)")
            }
            self.present(missing: preDenied, session: session, index: 0)
            self.drainWaiting()
        }
    }

    private func drainWaiting() {
        guard !requesting, !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        ensure(mediaType: next.0, session: next.1, completion: next.2)
    }

    func reset(session: String) {
        shownDialogs = shownDialogs.filter { !$0.hasPrefix("\(session)|") }
    }

    private func present(missing: [CallKitPermissionKind], session: String, index: Int) {
        guard index < missing.count else { return }
        let kind = missing[index]
        let key = "\(session)|\(kind)"
        if shownDialogs.contains(key) {
            present(missing: missing, session: session, index: index + 1)
            return
        }
        shownDialogs.insert(key)
        CallKitPermissionDialog.show(kind: kind) { [weak self] continueNext in
            guard continueNext else { return }
            self?.present(missing: missing, session: session, index: index + 1)
        }
    }

    private func resolve(_ kinds: [CallKitPermissionKind], index: Int,
                         missing: [CallKitPermissionKind], preDenied: [CallKitPermissionKind],
                         completion: @escaping ([CallKitPermissionKind], [CallKitPermissionKind]) -> Void) {
        guard index < kinds.count else {
            DispatchQueue.main.async { completion(missing, preDenied) }
            return
        }
        let kind = kinds[index]
        check(kind) { [weak self] granted, alreadyDenied in
            var missing = missing
            var preDenied = preDenied
            if !granted {
                missing.append(kind)
                if alreadyDenied { preDenied.append(kind) }
            }
            self?.resolve(kinds, index: index + 1, missing: missing, preDenied: preDenied, completion: completion)
        }
    }

    private func check(_ kind: CallKitPermissionKind, completion: @escaping (Bool, Bool) -> Void) {
        switch kind {
        case .microphone:
            if #available(iOS 17.0, *) {
                switch AVAudioApplication.shared.recordPermission {
                case .granted:
                    completion(true, false)
                case .undetermined:
                    AVAudioApplication.requestRecordPermission { granted in
                        DispatchQueue.main.async { completion(granted, false) }
                    }
                default:
                    completion(false, true)
                }
            } else {
                switch AVAudioSession.sharedInstance().recordPermission {
                case .granted:
                    completion(true, false)
                case .undetermined:
                    AVAudioSession.sharedInstance().requestRecordPermission { granted in
                        DispatchQueue.main.async { completion(granted, false) }
                    }
                default:
                    completion(false, true)
                }
            }
        case .camera:
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                completion(true, false)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    DispatchQueue.main.async { completion(granted, false) }
                }
            default:
                completion(false, true)
            }
        }
    }
}
