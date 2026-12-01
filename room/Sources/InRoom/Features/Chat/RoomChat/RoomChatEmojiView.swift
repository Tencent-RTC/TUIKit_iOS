import UIKit
import SnapKit

final class RoomChatEmojiView: UIView {

    static let supportedEmojis = [
        "😀", "😂", "🤣", "😊", "😍", "🥰", "😘", "😜", "🤔", "😎", "🥳", "😢", "😱", "🤗", "🙌", "💪", "👍", "👏", "❤️", "🔥", "⭐", "🎉",
        "🎊", "💯", "😇", "🤩", "😋", "🤭", "😏", "🥺", "😤", "🫡", "👋", "✌️", "🤝", "💐", "🌹", "🏆", "🎵", "💡",
    ]

    var onSelect: ((String) -> Void)?

    private let contentStack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupViews() {
        addSubview(contentStack)
        for row in 0..<5 {
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.distribution = .fillEqually
            for column in 0..<8 {
                let button = UIButton(type: .custom)
                button.setTitle(Self.supportedEmojis[row * 8 + column], for: .normal)
                button.titleLabel?.font = UIFont.systemFont(ofSize: 24, weight: .regular)
                button.addTarget(self, action: #selector(handleEmojiTap(_:)), for: .touchUpInside)
                rowStack.addArrangedSubview(button)
            }
            contentStack.addArrangedSubview(rowStack)
        }
    }

    private func setupConstraints() {
        contentStack.snp.makeConstraints {
            $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8))
        }
    }

    private func setupStyles() {
        backgroundColor = .roomKitBgSurface
        contentStack.axis = .vertical
        contentStack.distribution = .fillEqually
    }

    private func setupBindings() {}
}

extension RoomChatEmojiView {
    @objc private func handleEmojiTap(_ sender: UIButton) {
        guard let emoji = sender.title(for: .normal) else { return }
        onSelect?(emoji)
    }
}
