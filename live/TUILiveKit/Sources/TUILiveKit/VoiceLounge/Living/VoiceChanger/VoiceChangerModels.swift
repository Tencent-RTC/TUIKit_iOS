import Combine
import UIKit

// MARK: - AI voices

enum AIVoiceTier: String, CaseIterable {
    case basic = "基础"
    case advanced = "进阶"
    case flagship = "旗舰"

    var access: VoiceAccess { self == .basic ? .free : .member }
    var showsDiamond: Bool { self != .basic }
}

enum VoiceAccess {
    case free
    case member
}

/// A single AI voice entry. `coverName` / `avatarName` point at image assets that
/// the design team will drop in later; until then a gradient placeholder built
/// from `gradient` stands in (see `VoiceChangerArt`).
struct AIVoice: Equatable {
    let id: String
    let name: String
    let timbre: String
    let tier: AIVoiceTier
    let quote: String
    let previewPitch: Double
    let isNew: Bool
    let gradient: [UIColor]

    var access: VoiceAccess { tier.access }

    /// Portrait asset name. The design team's 立绘 ship under the
    /// `livekit_voiceroom_vc_ai_<id>` convention; a missing asset falls back to
    /// the gradient placeholder so the UI never breaks.
    var coverName: String { "livekit_voiceroom_vc_ai_\(id)" }
    var avatarName: String { coverName }

    static func == (lhs: AIVoice, rhs: AIVoice) -> Bool { lhs.id == rhs.id }
}

extension AIVoice {
    /// 保留既有下标，兼容旧客户端通过角色下标同步麦位头像。
    static let catalog: [AIVoice] = [
        AIVoice(
            id: "luolimeimei", name: "萝莉妹妹", timbre: "软萌萝莉音", tier: .flagship, quote: "哥哥你回来啦", previewPitch: 8,
            isNew: false, gradient: [UIColor(hex: 0xFFB6D5), UIColor(hex: 0xF7A0C0)]),
        AIVoice(
            id: "sajiaonv", name: "撒娇女", timbre: "甜糯撒娇音", tier: .basic, quote: "你终于来啦，别离开我好吗", previewPitch: 8,
            isNew: true, gradient: [UIColor(hex: 0xFF8FC0), UIColor(hex: 0xFF6FA5)]),
        AIVoice(
            id: "nvdaxuesheng", name: "女大学生", timbre: "元气甜妹音", tier: .advanced, quote: "嗨～ 你来啦", previewPitch: 8,
            isNew: true, gradient: [UIColor(hex: 0xFF6FAE), UIColor(hex: 0xFFB07A)]),
        AIVoice(
            id: "linmingyuan", name: "高冷御姐", timbre: "清冷御姐音", tier: .flagship, quote: "别急，慢慢说我在听", previewPitch: -2,
            isNew: false, gradient: [UIColor(hex: 0x8B6BFF), UIColor(hex: 0xC06BFF)]),
        AIVoice(
            id: "badaozongcai", name: "霸道总裁", timbre: "霸道总裁音", tier: .flagship, quote: "女人。你，惹到我了", previewPitch: -6,
            isNew: false, gradient: [UIColor(hex: 0x2F3A66), UIColor(hex: 0x8A6A3A)]),
        AIVoice(
            id: "nanzhubo", name: "男主播", timbre: "温柔知性音", tier: .advanced, quote: "各位朋友，晚上好", previewPitch: -6,
            isNew: false, gradient: [UIColor(hex: 0x3D8BFF), UIColor(hex: 0x6B6BFF)]),
        AIVoice(
            id: "dashu", name: "大叔", timbre: "沉稳大叔音", tier: .advanced, quote: "坐，都跟叔叔说", previewPitch: -6, isNew: false,
            gradient: [UIColor(hex: 0xA87B55), UIColor(hex: 0x5A3D28)]),
        AIVoice(
            id: "aojiaonaigou", name: "傲娇奶狗", timbre: "傲娇少年音", tier: .flagship, quote: "谁、谁要你陪了……不过你可以留下。",
            previewPitch: -6, isNew: true, gradient: [UIColor(hex: 0x8B6BFF), UIColor(hex: 0xC06BFF)]),
    ]

    /// 轮播按产品给定顺序排列；未参与轮播的角色仍保留原数据和下标。
    static let carouselIndices = [
        "sajiaonv", "nanzhubo", "dashu", "nvdaxuesheng", "linmingyuan", "luolimeimei", "badaozongcai",
    ].compactMap { id in catalog.firstIndex { $0.id == id } }

    /// 默认居中：撒娇女（第 1 张）。
    static let defaultID = "sajiaonv"

    static func index(of id: String) -> Int { catalog.firstIndex { $0.id == id } ?? 0 }

    static func indices(in tier: AIVoiceTier) -> [Int] { catalog.indices.filter { catalog[$0].tier == tier } }

    // MARK: - 魔音卡

    /// 单张魔音卡带来的变声时长（秒）。
    static let cardSeconds = 30
    static let cardTag = "魔音卡"
    static let cardTagPremium = "魔音卡·至尊"

    /// 后台礼物名 → 变声角色 id。礼物名、价格沿用后台配置，只有语聊房礼物面板的展示名换成角色名。
    /// 按中文原文比对：这是后台礼物配置的标识，不做本地化。
    private static let cardRoleIDs: [String: String] = ["超级跑车": "nanzhubo", "为你钟情": "sajiaonv", "浪漫舟游": "badaozongcai"]

    static func isCardGift(_ giftName: String) -> Bool { cardRoleIDs[giftName] != nil }

    /// 该礼物是不是魔音卡；是则返回角色下标，否则 nil。
    static func cardRoleIndex(_ giftName: String) -> Int? {
        guard let id = cardRoleIDs[giftName] else { return nil }
        return catalog.firstIndex { $0.id == id }
    }

    /// 魔音卡礼物 → 面板上展示的角色名。非卡礼物原样返回。
    static func cardDisplayName(_ giftName: String) -> String {
        guard let index = cardRoleIndex(giftName) else { return giftName }
        return catalog[index].name
    }
}

// MARK: - 魔音卡排队

/// 魔音卡排队与倒计时（纯状态，不持有 View / Timer）。
///
/// 规则：同一角色的卡累加到当前剩余时长；不同角色的卡排到队尾。播完一张后自动接上队首。
/// 主播端与观众端共用这套状态，保证两端显示的剩余秒数和「下一位」完全一致。
struct VoiceCardQueue {
    struct Card: Equatable {
        /// 本端收礼序号，用来区分同角色、同送礼人的两张卡。
        var serial = 0
        let roleIndex: Int
        var senderName: String
        var premium: Bool
        var senderID = ""
        var senderAvatar = ""
    }

    struct Snapshot: Equatable {
        var card: Card?
        var left: Int = 0
        var total: Int = 0
        var queued: [Card] = []
        var isSendLocked = false

        var sendWaitSeconds: Int { isSendLocked ? left + queued.count * AIVoice.cardSeconds : 0 }
        var isEmpty: Bool { card == nil && queued.isEmpty }

        /// 当前卡播完后接上的那一张。
        var next: Card? { queued.first }
    }

    private var queue: [Card] = []
    private var current: Card?
    private var left = 0
    private var total = 0

    private var isSendLocked = false

    /// 入队时只记录门禁；已经扣费的收礼回调一律按原规则兑现。
    mutating func enqueue(_ card: Card) -> Bool {
        let activeCount = (left + AIVoice.cardSeconds - 1) / AIVoice.cardSeconds
        if activeCount + queue.count + 1 >= 3 { isSendLocked = true }
        if let now = current, now.roleIndex == card.roleIndex {
            left += AIVoice.cardSeconds
            total += AIVoice.cardSeconds
            return false
        }
        queue.append(card)
        if current == nil { advance() }
        return true
    }

    /// 结束当前卡并接上队首。
    mutating func finishCurrent() { advance() }

    mutating func clear() {
        queue.removeAll()
        current = nil
        left = 0
        total = 0
        isSendLocked = false
    }

    /// 每秒推进一次；返回 true 表示角色需要切到下一张（或恢复原声）。
    mutating func tick() -> Bool {
        guard current != nil else { return false }
        left -= 1
        if left > 0 { return false }
        advance()
        return true
    }

    var snapshot: Snapshot {
        Snapshot(card: current, left: max(left, 0), total: total, queued: queue, isSendLocked: isSendLocked)
    }

    private mutating func advance() {
        current = queue.isEmpty ? nil : queue.removeFirst()
        if current == nil {
            left = 0
            total = 0
            isSendLocked = false
        } else {
            left = AIVoice.cardSeconds
            total = AIVoice.cardSeconds
        }
    }
}

// MARK: - Basic (formant) presets

/// A formant preset. `point` is the normalized tuning position in [-1, 1]:
/// x = pitch (低沉 … 尖细), y = thickness (厚重 … 明亮).
struct FormantPreset: Equatable {
    let id: String
    let name: String
    let desc: String
    let point: CGPoint
    let gradient: [UIColor]

    /// Portrait asset name (basic 立绘 ship as `livekit_voiceroom_vc_basic_<id>`).
    /// `custom` has no portrait — it uses a parameter-derived fingerprint instead.
    /// A couple of design ids differ from the asset slug, so remap here.
    var coverName: String {
        let slug: String
        switch id {
        case "ethereal": slug = "ether"
        case "bearkid": slug = "kid"
        default: slug = id
        }
        return "livekit_voiceroom_vc_basic_\(slug)"
    }
    var hasPortrait: Bool { id != "custom" }
}

extension FormantPreset {
    static let custom = FormantPreset(
        id: "custom", name: LiveKitResources.localizedString("tuilivekit.voiceroom.audio.voice_custom"), desc: "",
        point: .zero, gradient: [])

    /// 调音盘带立绘的预设。
    static let cards: [FormantPreset] = [
        FormantPreset(
            id: "monster", name: "怪兽", desc: "震撼低吼", point: CGPoint(x: -0.83, y: -0.8),
            gradient: [UIColor(hex: 0x2FA84F), UIColor(hex: 0x123A1E)]),
        FormantPreset(
            id: "uncle", name: "大叔", desc: "低沉沧桑", point: CGPoint(x: -0.42, y: -0.45),
            gradient: [UIColor(hex: 0x6E7B8C), UIColor(hex: 0x2A3340)]),
        FormantPreset(
            id: "ethereal", name: "空灵", desc: "缥缈通透", point: CGPoint(x: -0.25, y: 0.75),
            gradient: [UIColor(hex: 0x7FD6F0), UIColor(hex: 0x2C5A72)]),
        FormantPreset(
            id: "bearkid", name: "熊孩子", desc: "调皮捣蛋", point: CGPoint(x: 0.33, y: 0.2),
            gradient: [UIColor(hex: 0xE8B06A), UIColor(hex: 0x6E4B2A)]),
        FormantPreset(
            id: "loli", name: "萝莉", desc: "奶声奶气", point: CGPoint(x: 0.75, y: 0.6),
            gradient: [UIColor(hex: 0xFFB6D5), UIColor(hex: 0xF7E1C7)]),
    ]

    /// 调音盘上的预设图钉 = 全部 5 个预设。
    static let padMarks: [FormantPreset] = cards
}

// MARK: - Saved + recent

/// A user-crafted voice saved under "我的 / 我保存的". Cover art is derived from
/// the tuning parameters, so every saved voice looks unique without an asset.
struct SavedVoice: Equatable {
    let id: String
    var name: String
    let pitch: Double
    let thickness: Double

    var pitchText: String { String(format: "%+.1f", pitch) }
    var thicknessText: String { String(format: "%.2f", thickness) }
    var subtitle: String {
        let tone = pitch >= 0 ? "尖细" : "低沉"
        let body = thickness >= 0 ? "明亮" : "厚重"
        return "\(tone) · \(body)"
    }

    var gradient: [UIColor] {
        let hue = CGFloat((pitch + 10) / 20).clamped01
        let start = UIColor(hue: 0.78 + hue * 0.1, saturation: 0.7, brightness: 0.85, alpha: 1)
        let end = UIColor(hue: 0.9 + hue * 0.05, saturation: 0.85, brightness: 0.6, alpha: 1)
        return [start, end]
    }
}

/// The currently applied voice. Drives the seat avatar badge, the bottom-bar
/// icon and the "我的" current-voice card.
enum AppliedVoice: Equatable {
    case original
    case ai(AIVoice)
    case basicPreset(FormantPreset)
    case custom(SavedVoice)

    var isOriginal: Bool {
        if case .original = self { return true };
        return false
    }

    var displayName: String {
        switch self {
        case .original: return LiveKitResources.localizedString("tuilivekit.voiceroom.voice.original")
        case .ai(let voice): return voice.name
        case .basicPreset(let preset): return preset.name
        case .custom(let saved): return saved.name
        }
    }

    var sourceLabel: String {
        switch self {
        case .original: return ""
        case .ai: return LiveKitResources.localizedString("tuilivekit.voiceroom.voice.tab_ai")
        case .basicPreset, .custom: return LiveKitResources.localizedString("tuilivekit.voiceroom.voice.tab_basic")
        }
    }
}

/// A recently-used entry (both AI and basic voices are recorded).
struct RecentVoice: Equatable {
    let voice: AppliedVoice
    var name: String { voice.displayName }
    var source: String { voice.sourceLabel }
}

// MARK: - Store

/// 已应用的变声音色和魔音卡状态；试听不写入此状态。
@MainActor final class VoiceChangerStore {
    static let shared = VoiceChangerStore()

    let changes = PassthroughSubject<Void, Never>()

    private(set) var applied: AppliedVoice = .original
    private(set) var roomGeneration = 0
    private(set) var saved: [SavedVoice] = []
    private(set) var recent: [RecentVoice] = []

    private init() {}

    // MARK: Apply

    func apply(_ voice: AppliedVoice, canApply: (() -> Bool)? = nil, onApplied: (() -> Void)? = nil) {
        if case .ai(let ai) = voice {
            VoiceChangerAIEngine.apply(
                roleID: ai.id, canApply: canApply,
                onApplied: { [weak self] in
                    guard let self else { return }
                    self.commit(voice)
                    onApplied?()
                })
        } else {
            VoiceChangerAIEngine.reset()
            commit(voice)
            onApplied?()
        }
    }

    private func commit(_ voice: AppliedVoice) {
        applied = voice
        isCardVoice = false
        if !voice.isOriginal { pushRecent(voice) }
        changes.send()
    }

    func endVoiceSession() {
        roomGeneration += 1
        restoreOriginal()
    }

    func restoreOriginal() {
        applied = .original
        isCardVoice = false
        VoiceChangerAIEngine.reset()
        changes.send()
    }

    // MARK: 魔音卡

    /// 魔音卡剩余秒数；大于 0 时主播名牌显示秒数倒计时。
    private(set) var cardSecondsLeft = 0
    /// 当前声音是否由魔音卡驱动。
    private(set) var isCardVoice = false

    /// 魔音卡生效：静默切到卡面角色，不触发会员试用。
    /// 机型跑不动 AI 模型时引擎内部不下发，但卡面状态（头像、名牌秒数）照常展示。
    func applyCard(_ voice: AIVoice) {
        VoiceLoungeVoiceTuner.shared.clearCustom()
        applied = .ai(voice)
        isCardVoice = true
        VoiceChangerAIEngine.apply(roleID: voice.id, forCard: true)
        changes.send()
    }

    func setCardSecondsLeft(_ seconds: Int) {
        let next = max(0, seconds)
        guard next != cardSecondsLeft else { return }
        cardSecondsLeft = next
        changes.send()
    }

    /// 魔音卡全部结束：静默恢复原声。
    func restoreCard() {
        cardSecondsLeft = 0
        isCardVoice = false
        if applied.isOriginal { changes.send() } else { restoreOriginal() }
    }

    // MARK: Saved management

    @discardableResult func saveCustom(name: String, pitch: Double, thickness: Double) -> SavedVoice {
        let voice = SavedVoice(id: UUID().uuidString, name: name, pitch: pitch, thickness: thickness)
        saved.insert(voice, at: 0)
        changes.send()
        return voice
    }

    func deleteSaved(id: String) {
        saved.removeAll { $0.id == id }
        changes.send()
    }

    // MARK: Recent

    private func pushRecent(_ voice: AppliedVoice) {
        recent.removeAll { $0.voice == voice }
        recent.insert(RecentVoice(voice: voice), at: 0)
        if recent.count > 10 { recent.removeLast(recent.count - 10) }
    }
}

// MARK: - Helpers

extension UIColor {
    fileprivate convenience init(hex: Int) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

private extension CGFloat { var clamped01: CGFloat { Swift.min(1, Swift.max(0, self)) } }
