import AppKit
import ApplicationServices

/// AI apps don't publish when they are writing a reply, but they all show a Stop button while
/// they do. With Accessibility allowed, this looks for that button and nothing else: message
/// text is never read, stored or sent.
final class ReplyWatcher {
    struct Reply: Equatable { var place: String; var title: String? }

    static var allowed: Bool { AXIsProcessTrusted() }
    static func ask() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    private static let labels: Set<String> = ["stop", "stop response", "stop generating", "stop streaming",
                                              "stop answering", "stop generation", "cancel response", "interrupt"]
    private static let wanted = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXChildrenAttribute, "AXURL"] as CFArray
    private var woken: Set<pid_t> = []
    private var last: [pid_t: (reply: Reply?, next: Date)] = [:]
    private var cutShort: [pid_t: Int] = [:]

    init() { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.3) }   // for every element; the default is seconds each

    func reply(in pid: pid_t) -> Reply? {
        guard Self.allowed else { return nil }
        if let l = last[pid], Date() < l.next { return l.reply }
        let app = AXUIElementCreateApplication(pid)
        // Electron apps only build their accessibility tree when asked.
        if woken.insert(pid).inserted { AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) }
        let began = Date()
        var r: Reply?
        if let found = search(app, until: began.addingTimeInterval(1.5)) { r = found; cutShort[pid] = 0 }
        else {
            // The app is too busy to answer. That isn't "finished", unless it goes on.
            cutShort[pid, default: 0] += 1
            r = cutShort[pid]! <= 3 ? last[pid]?.reply : nil
        }
        let took = Date().timeIntervalSince(began)
        last[pid] = (r, Date().addingTimeInterval(max(1.5, took * 12)))   // stays under about 8% of one core
        return r
    }

    /// The box you type in is at the end of the page, so look from the end.
    /// Nil when it ran out of time; otherwise the reply, if there is one.
    private func search(_ app: AXUIElement, until end: Date) -> Reply?? {
        var windows: CFTypeRef?
        let answer = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows)
        if answer == .cannotComplete { return nil }
        guard answer == .success,
              let list = windows as? [AXUIElement] else { return .some(nil) }
        var stack = list.map { (el: $0, place: "", title: String?.none) }
        var seen = 0
        while let (el, place, title) = stack.popLast(), seen < 5000 {
            if Date() > end { return nil }
            seen += 1
            var out: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(el, Self.wanted, [], &out) == .success,
                  let v = out as? [Any], v.count == 5 else { continue }
            let role = v[0] as? String
            var here = (place, title)
            if role == "AXWebArea", let u = v[4] as? URL { here = (u.absoluteString, v[1] as? String) }
            // Claude Code sessions have rows of their own.
            if here.0.contains("claude.ai/code") || here.0.contains("claude.ai/epitaxy") { continue }
            if role == kAXButtonRole {
                let names = [v[1] as? String, v[2] as? String].compactMap { $0?.lowercased().trimmingCharacters(in: .whitespaces) }
                if names.contains(where: Self.labels.contains) { return .some(Reply(place: here.0, title: here.1)) }
                continue
            }
            for c in v[3] as? [AXUIElement] ?? [] { stack.append((c, here.0, here.1)) }
        }
        return .some(nil)
    }
}
