import Foundation

/// Everything the user can put in the notch or keep out of it.
enum Item: String, CaseIterable {
    case claude, claudeApp, duet, codex, grok, idle, music, event, tray, battery, wings, needsYou, finished, quietInFront

    var title: String {
        switch self {
        case .claude: return "Claude Code"
        case .claudeApp: return "Claude chats"
        case .codex: return "ChatGPT"
        case .duet: return "Claude Duet"
        case .grok: return "Grok Bot"
        case .quietInFront: return "Skip app in use"
        case .idle: return "Idle sessions"
        case .music: return "Music"
        case .event: return "Calendar"
        case .battery: return "Battery"
        case .tray: return "File tray"
        case .wings: return "Live status"
        case .needsYou: return "Needs-you alerts"
        case .finished: return "Finished alerts"
        }
    }
    static let groups: [(title: String, items: [Item])] = [
        ("Agents", [.claude, .claudeApp, .duet, .codex, .grok, .idle]),
        ("Extras", [.music, .event, .tray, .battery]),
        ("When closed", [.wings, .needsYou, .finished, .quietInFront]),
    ]
}

struct Prefs {
    private let store = UserDefaults.standard
    private(set) var on: Set<Item>
    private(set) var hidden: [String]   // session ids

    init() {
        store.register(defaults: ["event": false])
        on = Set(Item.allCases.filter { [store] in store.object(forKey: $0.rawValue) as? Bool ?? true })
        hidden = store.stringArray(forKey: "hiddenSessions") ?? []
    }
    mutating func set(_ item: Item, _ value: Bool) {
        if value { on.insert(item) } else { on.remove(item) }
        store.set(value, forKey: item.rawValue)
    }
    mutating func hide(_ id: String) { hidden.append(id); store.set(hidden, forKey: "hiddenSessions") }
    mutating func unhideAll() { hidden = []; store.removeObject(forKey: "hiddenSessions") }
}

extension Item {
    /// Whose icon stands for it. Claude Code in a terminal is still Claude.
    var iconBundle: String {
        switch self {
        case .duet: return "com.anthropic.aibo.macOS"
        case .codex: return "com.openai.codex"
        case .grok: return "com.anysphere.sand"
        default: return "com.anthropic.claudefordesktop"
        }
    }
}
