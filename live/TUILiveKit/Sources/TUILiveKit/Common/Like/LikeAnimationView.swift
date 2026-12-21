import AtomicXCore
import Combine
import UIKit

private enum LikeIconKind: String {
    case screenClick
    case receiveLike
    case buttonClick

    var animationKey: String { "livekit.\(rawValue)Like" }
}

private struct PlayingLikeIcon {
    let view: UIImageView
    let animator: CAAnimationGroup
}

final class LikeAnimationView: UIView {
    private enum Constants {
        static let screenClickIconSize: CGFloat = 40
        static let screenClickDuration: TimeInterval = 0.66
        static let receiveLikeIconSize: CGFloat = 24
        static let buttonClickIconSize: CGFloat = 36
        static let maximumIconCount = 14
        static let likeDrawables = [
            "livekit_like_thumb", "livekit_like_thumb", "livekit_like_heart", "livekit_like_heart",
            "livekit_like_double_heart", "livekit_like_fire", "livekit_like_sparkle",
        ]
    }

    private var screenClickIconList: [PlayingLikeIcon] = []
    private var receiveLikeIconList: [PlayingLikeIcon] = []
    private var buttonClickIconList: [PlayingLikeIcon] = []
    private var pendingLikePopList: [DispatchWorkItem] = []
    private var currentLiveID: String?
    private var likeStore: LikeStore?
    private var likeCancellables = Set<AnyCancellable>()
    private var sendAction: ((Int) -> Void)?
    private var pendingLikeCount = 0
    private var lastLikeSendTime: TimeInterval?
    private var flushTask: DispatchWorkItem?
    private var generation = UUID()
    private var stageTapEnabled = false
    private var lastTapAt: TimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { unbind() }
    }

    func bind(liveID: String) {
        guard !liveID.isEmpty else {
            unbind()
            return
        }
        guard liveID != currentLiveID else { return }
        resetSender()
        likeCancellables.removeAll()
        currentLiveID = liveID
        let store = LikeStore.create(liveID: liveID)
        likeStore = store
        store.likeEventPublisher.receive(on: DispatchQueue.main).sink { [weak self] event in
            guard let self else { return }
            if case let .onReceiveLikesMessage(eventLiveID, totalLikesReceived, _) = event,
                eventLiveID == self.currentLiveID
            {
                self.handleReceiveLikesMessage(count: Int(min(totalLikesReceived, 6)))
            }
        }.store(in: &likeCancellables)
        sendAction = { count in
            store.sendLike(count: UInt(count)) { result in
                if case let .failure(error) = result {
                    LiveKitLog.error(
                        "sendLike failed, liveID:\(liveID), count:\(count), code:\(error.code), desc:\(error.message)")
                }
            }
        }
    }

    func unbind() {
        resetSender()
        likeCancellables.removeAll()
        likeStore = nil
        currentLiveID = nil
        lastTapAt = 0
        removeAllAnimations()
    }

    func showButtonLike(from origin: CGPoint) {
        showButtonClickAnimator(origin: origin, drawable: randomDrawable())
        sendLike()
    }

    func enableTouchInteraction() {
        stageTapEnabled = true
        lastTapAt = 0
    }

    func resetStageTap() { lastTapAt = 0 }

    func handleStageTap(at point: CGPoint) {
        guard stageTapEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let isContinuous = now - lastTapAt <= 0.42
        lastTapAt = now
        guard isContinuous else { return }
        showStageLike(at: point)
    }

    func showStageLike(at point: CGPoint) {
        let drawable = randomDrawable()
        sendLike()
        showScreenClickAnimator(point: point, drawable: drawable, iconSize: Constants.screenClickIconSize)
        showReceiveLikeAnimator(origin: defaultAuxiliaryOrigin(), drawable: drawable)
    }

    func removeAllAnimations() {
        pendingLikePopList.forEach { $0.cancel() }
        pendingLikePopList.removeAll()
        (screenClickIconList + receiveLikeIconList + buttonClickIconList).forEach { icon in
            icon.view.layer.removeAllAnimations()
            icon.view.removeFromSuperview()
        }
        screenClickIconList.removeAll()
        receiveLikeIconList.removeAll()
        buttonClickIconList.removeAll()
        layer.removeAllAnimations()
        subviews.forEach {
            $0.layer.removeAllAnimations()
            $0.removeFromSuperview()
        }
    }

    private func sendLike() {
        guard sendAction != nil else { return }
        pendingLikeCount += 1
        let elapsed = lastLikeSendTime.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 6
        if elapsed >= 6 {
            flushLikes()
        } else if flushTask == nil {
            let currentGeneration = generation
            let task = DispatchWorkItem { [weak self] in
                guard let self, self.generation == currentGeneration else { return }
                self.flushLikes()
            }
            flushTask = task
            DispatchQueue.main.asyncAfter(deadline: .now() + 6 - elapsed, execute: task)
        }
    }

    private func flushLikes() {
        generation = UUID()
        flushTask?.cancel()
        flushTask = nil
        guard pendingLikeCount > 0 else { return }
        let count = pendingLikeCount
        pendingLikeCount = 0
        lastLikeSendTime = ProcessInfo.processInfo.systemUptime
        sendAction?(count)
    }

    private func resetSender() {
        generation = UUID()
        flushTask?.cancel()
        flushTask = nil
        sendAction = nil
        pendingLikeCount = 0
        lastLikeSendTime = nil
    }

    private func handleReceiveLikesMessage(count: Int) {
        let safeCount = min(6, max(1, count))
        let origin = defaultAuxiliaryOrigin()
        for index in 0..<safeCount {
            var task: DispatchWorkItem!
            task = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingLikePopList.removeAll { $0 === task }
                if self.window != nil { self.showReceiveLikeAnimator(origin: origin, drawable: self.randomDrawable()) }
            }
            pendingLikePopList.append(task)
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.12, execute: task)
        }
    }

    private func defaultAuxiliaryOrigin() -> CGPoint {
        let halfIcon = Constants.receiveLikeIconSize * 0.5
        return CGPoint(x: bounds.width - 28 - halfIcon, y: bounds.height - 96 - halfIcon)
    }

    private func iconList(_ kind: LikeIconKind) -> [PlayingLikeIcon] {
        switch kind {
        case .screenClick: return screenClickIconList
        case .receiveLike: return receiveLikeIconList
        case .buttonClick: return buttonClickIconList
        }
    }

    private func updateIconList(_ kind: LikeIconKind, _ list: [PlayingLikeIcon]) {
        switch kind {
        case .screenClick: screenClickIconList = list
        case .receiveLike: receiveLikeIconList = list
        case .buttonClick: buttonClickIconList = list
        }
    }

    private func startAnimator(
        kind: LikeIconKind, view: UIImageView, animator: CAAnimationGroup, duration: TimeInterval,
    ) {
        var icons = iconList(kind)
        if icons.count >= 14 {
            let earliest = icons.removeFirst()
            earliest.view.layer.removeAllAnimations()
            earliest.view.removeFromSuperview()
        }
        icons.append(PlayingLikeIcon(view: view, animator: animator))
        updateIconList(kind, icons)
        view.layer.add(animator, forKey: kind.animationKey)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self, weak view] in
            guard let self, let view else { return }
            view.layer.removeAllAnimations()
            view.removeFromSuperview()
            var current = self.iconList(kind)
            current.removeAll { $0.view === view }
            self.updateIconList(kind, current)
        }
    }

    private func showScreenClickAnimator(point: CGPoint, drawable: String, iconSize: CGFloat) {
        guard let image = LiveKitResources.image(named: drawable) else { return }
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.frame = CGRect(x: point.x - iconSize * 0.5, y: point.y - iconSize, width: iconSize, height: iconSize)
        imageView.layer.shadowColor = UIColor.black.cgColor
        imageView.layer.shadowOpacity = 0.3
        imageView.layer.shadowOffset = CGSize(width: 0, height: 5)
        imageView.layer.shadowRadius = 7
        imageView.layer.anchorPoint = CGPoint(x: 0.5, y: 0.62)
        imageView.layer.position = CGPoint(x: imageView.frame.midX, y: imageView.frame.minY + iconSize * 0.62)
        addSubview(imageView)

        let transforms = CAKeyframeAnimation(keyPath: "transform")
        transforms.values = [
            transform(scale: 0.04, rotation: -28, translationY: 0), transform(scale: 1, rotation: -28, translationY: 0),
            transform(scale: 1, rotation: 8, translationY: 0), transform(scale: 1, rotation: -4, translationY: 0),
            transform(scale: 1.18, rotation: -4, translationY: -6),
        ].map(NSValue.init(caTransform3D:))
        transforms.keyTimes = [0, 0.30303, 0.51515, 0.65152, 1]
        transforms.timingFunctions = [
            CAMediaTimingFunction(controlPoints: 0.2, 0.82, 0.32, 1),
            CAMediaTimingFunction(controlPoints: 0.18, 0.72, 0.24, 1),
            CAMediaTimingFunction(controlPoints: 0.24, 0.76, 0.3, 1), CAMediaTimingFunction(name: .easeOut),
        ]

        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = [1, 1, 1, 1, 0]
        opacity.keyTimes = transforms.keyTimes

        let group = CAAnimationGroup()
        group.animations = [transforms, opacity]
        group.duration = Constants.screenClickDuration
        group.timingFunction = CAMediaTimingFunction(name: .linear)
        group.isRemovedOnCompletion = false
        group.fillMode = .forwards
        startAnimator(kind: .screenClick, view: imageView, animator: group, duration: Constants.screenClickDuration)
    }

    private func showReceiveLikeAnimator(origin: CGPoint, drawable: String) {
        guard let image = LiveKitResources.image(named: drawable) else { return }
        let originOffsetX = CGFloat.random(in: -8...8)
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.frame = CGRect(
            x: origin.x + originOffsetX - Constants.receiveLikeIconSize * 0.5,
            y: origin.y - Constants.receiveLikeIconSize * 0.5, width: Constants.receiveLikeIconSize,
            height: Constants.receiveLikeIconSize)
        imageView.layer.shadowColor = UIColor.black.cgColor
        imageView.layer.shadowOpacity = 0.24
        imageView.layer.shadowOffset = CGSize(width: 0, height: 3)
        imageView.layer.shadowRadius = 5
        addSubview(imageView)

        let rise = CGFloat.random(in: 120...140)
        let x1 = -CGFloat.random(in: 4...6)
        let x2 = -CGFloat.random(in: 1...3)
        let x3 = -CGFloat.random(in: 5...7)
        let x4 = -CGFloat.random(in: 3...5)

        let transform = CAKeyframeAnimation(keyPath: "transform.translation")
        transform.values = [
            NSValue(cgSize: .zero), NSValue(cgSize: CGSize(width: x1, height: -rise * 0.34)),
            NSValue(cgSize: CGSize(width: x2, height: -rise * 0.66)),
            NSValue(cgSize: CGSize(width: x3, height: -rise * 0.78)), NSValue(cgSize: CGSize(width: x4, height: -rise)),
        ]
        transform.keyTimes = [0, 0.34, 0.66, 0.78, 1]

        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = [0.38, 0.38, 0.38, 0.38, 0]
        opacity.keyTimes = transform.keyTimes

        let duration = TimeInterval.random(in: 1.8...2.05)
        let group = CAAnimationGroup()
        group.animations = [transform, opacity]
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: .linear)
        group.isRemovedOnCompletion = false
        group.fillMode = .forwards
        startAnimator(kind: .receiveLike, view: imageView, animator: group, duration: duration)
    }

    private func showButtonClickAnimator(origin: CGPoint, drawable: String) {
        guard let image = LiveKitResources.image(named: drawable) else { return }
        let originOffsetX = CGFloat.random(in: -5...5)
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.frame = CGRect(
            x: origin.x + originOffsetX - Constants.buttonClickIconSize * 0.5,
            y: origin.y - Constants.buttonClickIconSize * 0.5, width: Constants.buttonClickIconSize,
            height: Constants.buttonClickIconSize)
        imageView.layer.shadowColor = UIColor.black.cgColor
        imageView.layer.shadowOpacity = 0.28
        imageView.layer.shadowOffset = CGSize(width: 0, height: 3)
        imageView.layer.shadowRadius = 5
        addSubview(imageView)

        let rise = CGFloat.random(in: 120...150)
        let x1 = -CGFloat.random(in: 4...6)
        let x2 = -CGFloat.random(in: 1...3)
        let x3 = -CGFloat.random(in: 5...7)
        let x4 = -CGFloat.random(in: 3...5)

        let transform = CAKeyframeAnimation(keyPath: "transform")
        transform.values = [
            buttonTransform(x: 0, y: 0, scale: 0.2), buttonTransform(x: 0, y: -70, scale: 1),
            buttonTransform(x: x1, y: -(70 + rise * 0.34), scale: 1),
            buttonTransform(x: x2, y: -(70 + rise * 0.66), scale: 1),
            buttonTransform(x: x3, y: -(70 + rise * 0.78), scale: 1), buttonTransform(x: x4, y: -(70 + rise), scale: 1),
        ].map(NSValue.init(caTransform3D:))
        transform.keyTimes = [0, 0.125, 0.4225, 0.7025, 0.8075, 1]
        transform.timingFunctions = [
            CAMediaTimingFunction(controlPoints: 0.16, 0.78, 0.24, 1), CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(name: .linear), CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(name: .linear),
        ]

        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = [1, 1, 0.66, 0.34, 0.22, 0]
        opacity.keyTimes = transform.keyTimes

        let duration = TimeInterval.random(in: 1.5...1.7)
        let group = CAAnimationGroup()
        group.animations = [transform, opacity]
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: .linear)
        group.isRemovedOnCompletion = false
        group.fillMode = .forwards
        startAnimator(kind: .buttonClick, view: imageView, animator: group, duration: duration)
    }

    private func randomDrawable() -> String { Constants.likeDrawables.randomElement() ?? "livekit_like_heart" }

    private func transform(scale: CGFloat, rotation: CGFloat, translationY: CGFloat) -> CATransform3D {
        var value = CATransform3DMakeTranslation(0, translationY, 0)
        value = CATransform3DRotate(value, rotation * .pi / 180, 0, 0, 1)
        return CATransform3DScale(value, scale, scale, 1)
    }

    private func buttonTransform(x: CGFloat, y: CGFloat, scale: CGFloat) -> CATransform3D {
        var value = CATransform3DMakeScale(scale, scale, 1)
        value.m41 = x
        value.m42 = y
        return value
    }
}
