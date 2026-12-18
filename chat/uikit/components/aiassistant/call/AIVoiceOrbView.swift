import UIKit

public final class AIVoiceOrbView: UIView {
    private let orb = VoiceOrbView()

    public var animationEnabled: Bool {
        get { orb.animationEnabled }
        set { orb.animationEnabled = newValue }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        orb.auroraStyle = true
        orb.auroraOnDark = false
        orb.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(orb)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func layoutSubviews() {
        super.layoutSubviews()
        orb.frame = bounds
    }
}
