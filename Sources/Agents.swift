import AppKit
import Darwin

enum AgentState: Int { case waiting = 0, working, unread, done, idle }

struct Agent: Identifiable, Equatable {
    var id: String
    var item: Item            // the Customize switch that controls it
    var source: String
    var name: String
    var folder: String
    var state: AgentState
    var since: Date
    var detail: String?
    var pid: Int32?
    var link: URL?
    var bundle: String?       // the app it lives in
    var unread = 0
    var isApp = false
    /// Whose icon stands for it. Claude Code in a terminal is still Claude.
    var iconBundle: String {
        switch item {
        case .codex: return "com.openai.codex"
        case .app: return bundle ?? ""
        default: return "com.anthropic.claudefordesktop"
        }
    }
}

/// Reads what Claude Code and Codex already write to disk. Read-only.
final class AgentReader {
    private let home = ProcessInfo.processInfo.environment["NOTCH_HOME"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser   // NOTCH_HOME: point at test data
    private let fm = FileManager.default
    private var transcripts: [String: URL] = [:]
    private var activity: [String: (stamp: Date, text: String?)] = [:]
    private let apps = AppReader()
    private var hosts: [Int32: String] = [:]
    private var codexFiles: [URL] = []
    private var codexScan = Date.distantPast
    private var codexMeta: [String: (id: String, cwd: String, user: Bool)] = [:]
    private var codexNames: [String: String] = [:]
    private var codexTurn: [String: (running: Bool, since: Date)] = [:]
    private var codexRead: [String: Date] = [:]
    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()

    func read(_ list: [AIApp]) -> [Agent] { claude() + (list.contains { $0.bundle == "com.openai.codex" && $0.on } ? codex() : []) + apps.read(list) }

    // MARK: Claude Code — one JSON file per live session

    private func claude() -> [Agent] {
        let dir = home.appendingPathComponent(".claude/sessions")
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            guard let d = object(try? Data(contentsOf: file)),
                  let pid = (d["pid"] as? NSNumber)?.int32Value,
                  let sid = d["sessionId"] as? String else { return nil }
            let started = ms(d["startedAt"]) ?? .distantPast
            // A process that began after the session did is a recycled pid.
            guard let info = processInfo(pid),
                  Double(info.pbi_start_tvsec) <= started.timeIntervalSince1970 + 5 else { return nil }

            let cwd = d["cwd"] as? String ?? ""
            let folder = (cwd as NSString).lastPathComponent
            let waitingFor = d["waitingFor"] as? String
            let status = d["status"] as? String ?? "idle"
            let state: AgentState = (waitingFor != nil || status == "waiting") ? .waiting
                : status == "idle" ? .idle : .working
            var link: URL?
            if let host = d["hostSessionId"] as? String {
                var c = URLComponents(string: "claude://code/continue")!
                c.queryItems = [URLQueryItem(name: "session", value: host)]
                link = c.url
            }
            let name = d["name"] as? String
            return Agent(id: sid, item: .claude, source: "Claude",
                         name: (name?.isEmpty == false ? name : nil) ?? folder, folder: folder, state: state,
                         since: ms(d["statusUpdatedAt"]) ?? started,
                         detail: state == .waiting ? waitingFor : state == .working ? claudeActivity(sid) : nil,
                         pid: pid, link: link, bundle: host(pid, desktop: d["entrypoint"] as? String == "claude-desktop"))
        }
    }

    /// The app showing a session: Claude itself, or the terminal or editor it runs in.
    private func host(_ pid: Int32, desktop: Bool) -> String? {
        if desktop { return "com.anthropic.claudefordesktop" }
        if hosts[pid] == nil { hosts[pid] = hostApp(pid)?.bundleIdentifier }
        return hosts[pid]
    }

    private func claudeActivity(_ sid: String) -> String? {
        if transcripts[sid] == nil {
            let root = home.appendingPathComponent(".claude/projects")
            for p in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
                let f = p.appendingPathComponent(sid + ".jsonl")
                if fm.fileExists(atPath: f.path) { transcripts[sid] = f; break }
            }
        }
        guard let file = transcripts[sid], let stamp = modified(file) else { return nil }
        if let hit = activity[sid], hit.stamp == stamp { return hit.text }
        var text = activity[sid]?.text
        search: for line in tail(file, 200_000).reversed() where line.contains("\"assistant\"") {
            guard let d = object(line.data(using: .utf8)), d["type"] as? String == "assistant",
                  let blocks = (d["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
            for b in blocks.reversed() where b["type"] as? String == "tool_use" {
                text = describe(b["name"] as? String ?? "", b["input"] as? [String: Any] ?? [:])
                break search
            }
        }
        activity[sid] = (stamp, text)
        return text
    }

    private func describe(_ tool: String, _ input: [String: Any]) -> String {
        func file(_ k: String) -> String { ((input[k] as? String ?? "a file") as NSString).lastPathComponent }
        switch tool {
        case "Bash": return input["description"] as? String ?? "Running a command"
        case "Read": return "Reading " + file("file_path")
        case "Write": return "Writing " + file("file_path")
        case "Edit", "NotebookEdit": return "Editing " + file("file_path")
        case "Grep", "Glob": return "Searching files"
        case "WebSearch", "WebFetch": return "Looking something up"
        case "Agent", "Task": return "Subagent: " + (input["description"] as? String ?? "working")
        default:
            let last = tool.components(separatedBy: "__").last ?? tool
            return "Using " + last.replacingOccurrences(of: "_", with: " ")
        }
    }

    // MARK: Codex — rollout logs; a turn is open between task_started and task_complete

    private func codex() -> [Agent] {
        if Date().timeIntervalSince(codexScan) > 10 { scanCodex() }
        return codexFiles.compactMap { file in
            guard let stamp = modified(file), let meta = codexInfo(file), meta.user else { return nil }
            let quiet = Date().timeIntervalSince(stamp)
            // The marker can scroll out of the tail during a long turn, so remember the last one.
            var turn = codexTurn[file.path] ?? (quiet < 60, stamp)
            if codexRead[file.path] != stamp { for line in tail(file, 200_000).reversed() where line.contains("\"event_msg\"") {
                guard let d = object(line.data(using: .utf8)),
                      let t = (d["payload"] as? [String: Any])?["type"] as? String else { continue }
                let at = (d["timestamp"] as? String).flatMap(iso.date(from:)) ?? stamp
                if t == "task_started" { turn = (true, at); break }
                if t == "task_complete" || t == "turn_aborted" { turn = (false, at); break }
            } }
            codexRead[file.path] = stamp
            codexTurn[file.path] = turn
            let working = turn.running && quiet < 900
            let folder = (meta.cwd as NSString).lastPathComponent
            return Agent(id: meta.id, item: .codex, source: "ChatGPT", name: codexNames[meta.id] ?? folder, folder: folder,
                         state: working ? .working : .idle, since: turn.since, detail: nil, pid: nil,
                         link: URL(string: "codex://threads/" + meta.id), bundle: "com.openai.codex")
        }
    }

    private func scanCodex() {
        codexScan = Date()
        let root = home.appendingPathComponent(".codex")
        var found: [URL] = []
        if let e = fm.enumerator(at: root.appendingPathComponent("sessions"),
                                 includingPropertiesForKeys: [.contentModificationDateKey]) {
            for case let f as URL in e where f.pathExtension == "jsonl" {
                if let m = modified(f), Date().timeIntervalSince(m) < 3 * 3600 { found.append(f) }
            }
        }
        codexFiles = found
        guard !found.isEmpty else { return }
        for line in tail(root.appendingPathComponent("session_index.jsonl"), 200_000) {
            if let d = object(line.data(using: .utf8)), let id = d["id"] as? String,
               let n = d["thread_name"] as? String { codexNames[id] = n }
        }
    }

    private func codexInfo(_ file: URL) -> (id: String, cwd: String, user: Bool)? {
        if let hit = codexMeta[file.path] { return hit }
        guard let h = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? h.close() }
        guard let data = try? h.read(upToCount: 1_000_000), let nl = data.firstIndex(of: 10),
              let p = object(data[..<nl])?["payload"] as? [String: Any],
              let id = p["id"] as? String else { return nil }
        let info = (id, p["cwd"] as? String ?? "", (p["thread_source"] as? String ?? "user") == "user")
        codexMeta[file.path] = info
        return info
    }

    // MARK: Helpers

    private func object(_ data: Data?) -> [String: Any]? {
        guard let data else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
    private func ms(_ v: Any?) -> Date? {
        (v as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
    }
    private func modified(_ url: URL) -> Date? {
        (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
    private func tail(_ url: URL, _ bytes: UInt64) -> [String] {
        guard let h = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? h.close() }
        let end = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: end > bytes ? end - bytes : 0)
        let data = (try? h.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }
}

func processInfo(_ pid: Int32) -> proc_bsdinfo? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
}

func hostApp(_ start: Int32) -> NSRunningApplication? {
    var pid = start
    while pid > 1 {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { return app }
        pid = Int32(bitPattern: processInfo(pid)?.pbi_ppid ?? 0)
    }
    return nil
}

/// Opens the exact session when there is a link for it, otherwise the app it lives in.
func reveal(_ agent: Agent) {
    if let link = agent.link, NSWorkspace.shared.urlForApplication(toOpen: link) != nil {
        NSWorkspace.shared.open(link)
    } else if agent.isApp, let b = agent.bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) {
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    } else if let pid = agent.pid {
        hostApp(pid)?.activate()
    }
}
