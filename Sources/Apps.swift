import AppKit

/// AI apps that keep no readable session list. We show that they are open, their
/// unread badge, whether they are replying (needs Accessibility), and for Grok Bot
/// whether it is running something on this Mac.
final class AppReader {
    private let apps: [(item: Item, name: String, bundle: String)] = [
        (.claudeApp, "Claude", "com.anthropic.claudefordesktop"),
        (.duet, "Claude Duet", "com.anthropic.aibo.macOS"),
        (.codex, "ChatGPT", "com.openai.codex"),
        (.grok, "Grok Bot", "com.anysphere.sand"),
    ]
    private var badges: [String: Int] = [:]
    private var checked = Date.distantPast
    private let watcher = ReplyWatcher()
    private var turns: [String: (reply: ReplyWatcher.Reply?, since: Date)] = [:]
    private let sample = ProcessInfo.processInfo.environment["NOTCH_HOME"].map { $0 + "/replies.json" }   // test data

    func read() -> [Agent] {
        let refresh = Date().timeIntervalSince(checked) > 3
        if refresh { checked = Date() }
        return apps.compactMap { app in
            guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundle).first else { return nil }
            if refresh { badges[app.bundle] = badge(app.bundle) }
            let unread = badges[app.bundle] ?? 0
            let reply = replying(app.bundle, running.processIdentifier)
            let onMac = app.item == .grok && grokBusy()
            let busy = onMac || reply != nil
            return Agent(id: "app:" + app.bundle, item: app.item, source: app.name, name: app.name, folder: "",
                         state: busy ? .working : unread > 0 ? .unread : .idle,
                         since: turns[app.bundle]?.since ?? running.launchDate ?? .distantPast,
                         detail: onMac ? "Running something on this Mac" : reply != nil ? replyLine(reply!, app.name) : unread > 0 ? "\(unread) unread" : "Open, nothing new",
                         pid: running.processIdentifier, link: nil, bundle: app.bundle, unread: unread, isApp: true)
        }
    }

    private func replying(_ bundle: String, _ pid: pid_t) -> ReplyWatcher.Reply? {
        let new = sample != nil ? sampled(bundle) : watcher.reply(in: pid)
        let old = turns[bundle]
        if new != nil, old?.reply == nil { turns[bundle] = (new, Date()) }
        else if new == nil, let old, old.reply != nil { turns[bundle] = (nil, Date()) }
        else if let new, let old { turns[bundle] = (new, old.since) }
        return new
    }
    private func sampled(_ bundle: String) -> ReplyWatcher.Reply? {
        guard let data = FileManager.default.contents(atPath: sample!),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: String] else { return nil }
        return d[bundle].map { .init(place: "", title: $0) }
    }
    private func replyLine(_ r: ReplyWatcher.Reply, _ app: String) -> String {
        var t = r.title ?? ""
        for s in [" - ", " \\ ", " | "] where t.hasSuffix(s + app) { t = String(t.dropLast((s + app).count)) }
        return t.isEmpty || t == app ? "Writing a reply" : "Replying in " + t
    }

    /// The Dock badge, as macOS reports it. Needs no permission.
    private func badge(_ bundle: String) -> Int {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo")
        p.arguments = ["-all", "info", "-only", "StatusLabel", bundle]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return 0 }
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        guard let r = out.range(of: "\"label\"=\"") else { return 0 }
        let label = out[r.upperBound...].prefix { $0 != "\"" }
        return label.isEmpty ? 0 : Int(label.filter(\.isNumber)) ?? 1   // a bare dot counts as one
    }

    private func grokBusy() -> Bool {
        let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".grokbot/local-exec-daemon.json")
        guard let data = try? Data(contentsOf: f),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let pid = (d["pid"] as? NSNumber)?.int32Value, processInfo(pid) != nil else { return false }
        return ((d["inflightCount"] as? NSNumber)?.intValue ?? 0) > 0
    }
}
