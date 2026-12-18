import Foundation
import UIKit
import SnapKit
import AtomicXCore

// Quick reaction row on top of the long-press menu (02-05): recent/picker emojis + expand button.
final class ReactionEmojiPanelView: UIView {
    static let rowHeight: CGFloat = 52

    var onMore: (() -> Void)?

    var onToggleEmoji: ((EmojiData) -> Void)?

    private static let quickEmojiCount = 6

    private static let cellSize: CGFloat = 30

    private static let horizontalPadding = CGFloat(SpacingScheme.smallSpacing)

    private let message: MessageInfo

    private let rowStack = UIStackView()

    init(message: MessageInfo) {
        self.message = message
        super.init(frame: .zero)
        constructViewHierarchy()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func constructViewHierarchy() {
        rowStack.axis = .horizontal
        rowStack.alignment = .center
        rowStack.distribution = .equalSpacing
        addSubview(rowStack)
        rowStack.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(Self.horizontalPadding)
            make.centerY.equalToSuperview()
        }
        for emoji in quickEmojiList() {
            rowStack.addArrangedSubview(buildEmojiCell(emoji))
        }
        rowStack.addArrangedSubview(buildMoreCell())
        snp.makeConstraints { make in
            make.height.equalTo(Self.rowHeight)
        }
    }

    private func buildEmojiCell(_ emoji: EmojiData) -> UIView {
        let control = TappableControl { [weak self] in self?.onToggleEmoji?(emoji) }
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.image = ReactionEmojiRenderer.image(for: emoji)
        control.addSubview(imageView)
        imageView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        control.snp.makeConstraints { make in
            make.width.height.equalTo(Self.cellSize)
        }
        return control
    }

    private func buildMoreCell() -> UIView {
        let control = TappableControl { [weak self] in self?.onMore?() }
        let icon = UIImageView()
        icon.contentMode = .scaleAspectFit
        icon.image = AtomicXChatResources.image(named: "message_reaction_more")
        control.addSubview(icon)
        icon.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        control.snp.makeConstraints { make in
            make.width.height.equalTo(Self.cellSize)
        }
        return control
    }

    private func quickEmojiList() -> [EmojiData] {
        let allEmojis = EmojiManager.shared.getPickerEmojis()
        guard !allEmojis.isEmpty else { return [] }
        let emojiByName = Dictionary(allEmojis.compactMap { emoji -> (String, EmojiData)? in
            guard let name = emoji.name else { return nil }
            return (name, emoji)
        }, uniquingKeysWith: { first, _ in first })
        var orderedNames: [String] = []
        orderedNames += message.reactionList.filter { $0.reactedByMyself }.map { $0.reactionID }
        let recentGroupID = EmojiManager.shared.reactionGroupID()
        orderedNames += EmojiManager.shared.getRecentEmojis(groupID: recentGroupID)
        orderedNames += allEmojis.compactMap { $0.name }

        var result: [EmojiData] = []
        var usedNames = Set<String>()
        for name in orderedNames {
            guard let emoji = emojiByName[name], usedNames.insert(name).inserted else { continue }
            result.append(emoji)
            if result.count >= Self.quickEmojiCount { break }
        }
        return result
    }
}

// MARK: - 轻量可点击容器（闭包回调）

private final class TappableControl: UIControl {
    private let handler: () -> Void

    init(handler: @escaping () -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func handleTap() { handler() }
}
