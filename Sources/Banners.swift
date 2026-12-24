import AppKit
import ApplicationServices

/// A notification from one of the followed apps.
struct Notice: Hashable {
    var bundle: String, title: String, body: String
    func open() {
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return }
        NSWorkspace.shared.openApplication(at: u, configuration: .init())
    }
}

/// Reads notification banners while they are on screen, with the same Accessibility permission as
/// chat progress. Only banners from followed apps are read; nothing is pressed, stored or sent.
final class BannerWatcher {
    private var seen: [Notice: Date] = [:]
    private var before: Set<Notice> = []
    /// A banner can vanish and return while it animates. After this, the same words are a new notification.
    private static let settle: TimeInterval = 15
    private let sample = ProcessInfo.processInfo.environment["NOTCH_HOME"].map { $0 + "/banners.json" }   // test data

    /// Banners that appeared since the last look.
    func fresh(_ apps: [AIApp]) -> [Notice] { news(in: sample.map(Self.read) ?? onScreen(apps)) }

    func news(in found: [Notice], now: Date = Date()) -> [Notice] {
        let new = found.filter { !before.contains($0) && now.timeIntervalSince(seen[$0] ?? .distantPast) > Self.settle }
        before = Set(found)
        for n in found { seen[n] = now }
        seen = seen.filter { now.timeIntervalSince($0.value) < Self.settle }
        // Many at once means Notification Center was opened, not that they are new.
        return new.count > 2 ? [] : new
    }

    /// Whose banner it is. The identifier names the app; without one, the description starts with its name.
    static func owner(identifier: String?, description: String?, apps: [AIApp]) -> AIApp? {
        if let identifier {
            let ids = identifier.components(separatedBy: CharacterSet(charactersIn: "=,;| "))
            return apps.first { ids.contains($0.bundle) }
        }
        return apps.first { a in description?.hasPrefix(a.name + ",") == true }
    }

    private func onScreen(_ apps: [AIApp]) -> [Notice] {
        guard ReplyWatcher.allowed, !apps.isEmpty,
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first?.processIdentifier
        else { return [] }
        let center = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(center, 0.3)
        var stack = Self.value(center, kAXWindowsAttribute) as? [AXUIElement] ?? [], out: [Notice] = [], looked = 0
        while let el = stack.popLast(), looked < 300 {
            looked += 1
            let kind = Self.value(el, kAXSubroleAttribute) as? String ?? ""
            guard kind == "AXNotificationCenterBanner" || kind == "AXNotificationCenterAlert" else {
                stack += Self.value(el, kAXChildrenAttribute) as? [AXUIElement] ?? []
                continue
            }
            let id = Self.value(el, "AXStackingIdentifier") as? String
            guard let app = Self.owner(identifier: id, description: id == nil ? Self.value(el, kAXDescriptionAttribute) as? String : nil, apps: apps)
            else { continue }
            let texts = Self.texts(in: el)
            guard let title = texts.first else { continue }
            out.append(Notice(bundle: app.bundle, title: title, body: texts.dropFirst().joined(separator: " ")))
        }
        return out
    }
    /// Title, subtitle and message, in that order.
    private static func texts(in banner: AXUIElement) -> [String] {
        var named: [String: String] = [:], plain: [String] = [], queue = [banner], looked = 0
        while !queue.isEmpty, looked < 40 {
            let el = queue.removeFirst(); looked += 1
            if value(el, kAXRoleAttribute) as? String == kAXStaticTextRole, let t = value(el, kAXValueAttribute) as? String, !t.isEmpty {
                if let id = value(el, kAXIdentifierAttribute) as? String, ["title", "subtitle", "body"].contains(id) { named[id] = t } else { plain.append(t) }
            }
            queue += value(el, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        let known = ["title", "subtitle", "body"].compactMap { named[$0] }
        return known.isEmpty ? plain : known
    }
    private static func value(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
    }
    private static func read(_ path: String) -> [Notice] {
        guard let d = FileManager.default.contents(atPath: path), let l = try? JSONDecoder().decode([[String]].self, from: d) else { return [] }
        return l.filter { $0.count == 3 }.map { Notice(bundle: $0[0], title: $0[1], body: $0[2]) }
    }
}
