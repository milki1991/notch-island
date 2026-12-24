import AppKit
import UniformTypeIdentifiers

/// An app the user wants to follow. Any app works; the known ones are only found automatically.
struct AIApp: Codable, Equatable, Identifiable {
    var bundle: String, name: String, on: Bool
    var id: String { bundle }

    init(bundle: String, name: String, on: Bool = true) { self.bundle = bundle; self.name = name; self.on = on }
    init?(at url: URL) {
        guard let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return nil }
        self.init(bundle: id, name: url.deletingPathExtension().lastPathComponent)
    }

    /// Matched by name, so web apps saved from a browser are found too.
    private static let known: Set<String> = [
        "claude", "claude duet", "chatgpt", "chatgpt atlas", "codex", "gemini", "google gemini", "google ai studio", "antigravity",
        "grok", "grok bot", "perplexity", "comet", "copilot", "microsoft copilot", "microsoft 365 copilot", "github copilot",
        "cursor", "windsurf", "kiro", "trae", "lovable", "manus", "genspark", "deepseek", "kimi", "qwen", "doubao", "mistral",
        "le chat", "le chat mistral", "poe", "you.com", "pi", "meta ai", "character.ai", "notebooklm", "lm studio", "ollama",
        "jan", "msty", "chatbox", "cherry studio", "anythingllm", "gpt4all", "boltai", "typingmind", "witsy", "librechat",
        "open webui", "raycast ai", "devin", "factory", "conductor", "duck.ai", "phind",
    ]
    static func installed() -> [AIApp] {
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        let folders = [URL(fileURLWithPath: "/Applications"), home, home.appendingPathComponent("Chrome Apps.localized"),
                       home.appendingPathComponent("Edge Apps.localized"), home.appendingPathComponent("Brave Browser Apps.localized")]
        var seen = Set<String>()
        return folders.flatMap { (try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.pathExtension == "app" && known.contains($0.deletingPathExtension().lastPathComponent.lowercased()) }
            .compactMap(AIApp.init(at:)).filter { seen.insert($0.bundle).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    static func choose(_ done: @escaping ([AIApp]) -> Void) {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]
        p.allowsMultipleSelection = true
        p.prompt = "Add"
        p.message = "Choose the AI apps you want to see in the notch."
        NSApp.activate(ignoringOtherApps: true)
        p.begin { if $0 == .OK { done(p.urls.compactMap(AIApp.init(at:))) } }
    }
}
