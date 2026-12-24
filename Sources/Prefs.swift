import Foundation

/// Everything the user can put in the notch or keep out of it.
enum Item: String, CaseIterable {
    case claude, codex, app, idle, music, event, tray, battery, wings, needsYou, finished, notices, quietInFront

    var title: String {
        switch self {
        case .claude: return "Claude Code sessions"
        case .codex, .app: return ""   // follow the AI app list
        case .quietInFront: return "Hide the app I'm using"
        case .idle: return "Idle apps and sessions"
        case .music: return "Music"
        case .event: return "Calendar"
        case .battery: return "Battery"
        case .tray: return "File tray"
        case .wings: return "Live status"
        case .needsYou: return "Needs-you alerts"
        case .finished: return "Finished alerts"
        case .notices: return "App notifications"
        }
    }
    static let groups: [(title: String, items: [Item])] = [
        ("Show", [.claude, .idle, .music, .event, .tray, .battery]),
        ("When closed", [.wings, .needsYou, .finished, .notices, .quietInFront]),
    ]
}

struct Prefs {
    private let store = UserDefaults.standard
    private(set) var on: Set<Item>
    private(set) var hidden: [String]   // session ids
    private(set) var apps: [AIApp]

    init() {
        store.register(defaults: ["event": false, "quietInFront": false])
        on = Set(Item.allCases.filter { [store] in store.object(forKey: $0.rawValue) as? Bool ?? true })
        hidden = store.stringArray(forKey: "hiddenSessions") ?? []
        if let d = store.data(forKey: "apps"), let l = try? JSONDecoder().decode([AIApp].self, from: d) { apps = l }
        else {
            // Keeps the choices made when these four were the only apps.
            let old = ["com.anthropic.claudefordesktop": "claudeApp", "com.anthropic.aibo.macOS": "duet",
                       "com.openai.codex": "codex", "com.anysphere.sand": "grok"]
            apps = AIApp.installed().map { [store] a in
                AIApp(bundle: a.bundle, name: a.name, on: old[a.bundle].flatMap { store.object(forKey: $0) as? Bool } ?? true)
            }
        }
    }
    mutating func set(_ item: Item, _ value: Bool) {
        if value { on.insert(item) } else { on.remove(item) }
        store.set(value, forKey: item.rawValue)
    }
    mutating func setApp(_ bundle: String, _ on: Bool) {
        guard let i = apps.firstIndex(where: { $0.bundle == bundle }) else { return }
        apps[i].on = on
        saveApps()
    }
    mutating func add(_ new: [AIApp]) {
        for a in new {
            if let i = apps.firstIndex(where: { $0.bundle == a.bundle }) { apps[i].on = true } else { apps.append(a) }
        }
        saveApps()
    }
    private func saveApps() { store.set(try? JSONEncoder().encode(apps), forKey: "apps") }
    func follows(_ bundle: String?) -> Bool { apps.contains { $0.bundle == bundle && $0.on } }
    mutating func hide(_ id: String) { hidden.append(id); store.set(hidden, forKey: "hiddenSessions") }
    mutating func unhideAll() { hidden = []; store.removeObject(forKey: "hiddenSessions") }
}
