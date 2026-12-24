import AppKit
import EventKit
import IOKit.ps

struct Battery: Equatable { var percent: Int; var charging: Bool }
struct Event: Equatable, Identifiable {
    var id: String, title: String, start: Date, end: Date, allDay: Bool, color: [Double], link: String?
}

func readBattery() -> Battery? {
    guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
    for s in list {
        guard let d = IOPSGetPowerSourceDescription(blob, s)?.takeUnretainedValue() as? [String: Any],
              d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let now = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
        else { continue }
        return Battery(percent: now * 100 / max, charging: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
    }
    return nil
}

final class CalendarFeed {
    var onChange: (() -> Void)?
    private let store = EKEventStore()
    private var status: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }
    private let sample = ProcessInfo.processInfo.environment["NOTCH_HOME"].map { $0 + "/events.json" }   // test data
    var granted: Bool { sample != nil || status == .fullAccess }
    var undecided: Bool { sample == nil && status == .notDetermined }

    func start() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.onChange?() }
    }
    /// macOS only asks once; after a "no" the switch lives in System Settings.
    func request(_ done: @escaping () -> Void) {
        if undecided { store.requestFullAccessToEvents { _, _ in DispatchQueue.main.async(execute: done) } }
        else if !granted, let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(u) }
    }
    /// What is on now and in the next 7 days, without declined or cancelled events.
    func upcoming() -> [Event] {
        let now = Date()
        if let sample { return Self.read(sample, now) }
        guard granted else { return [] }
        let p = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(7 * 86400), calendars: nil)
        return Self.order(store.events(matching: p).filter { e in
            e.endDate > now && e.status != .canceled
                && e.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined
        }.map { e in
            let c = e.calendar.flatMap { NSColor(cgColor: $0.cgColor)?.usingColorSpace(.sRGB) } ?? .white
            return Event(id: "\(e.eventIdentifier ?? e.title ?? "")@\(e.startDate.timeIntervalSince1970)",
                         title: e.title ?? "Untitled event", start: e.startDate, end: e.endDate, allDay: e.isAllDay,
                         color: [c.redComponent, c.greenComponent, c.blueComponent],
                         link: e.eventIdentifier.map { "ical://ekevent/\($0)?method=show&options=more" })
        })
    }
    private static func order(_ l: [Event]) -> [Event] {
        // The same holiday or invite often sits in several calendars.
        var seen = Set<String>()
        return Array(l.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
            .filter { seen.insert("\($0.title)|\($0.start.timeIntervalSince1970)|\($0.end.timeIntervalSince1970)").inserted }.prefix(20))
    }
    private static func read(_ path: String, _ now: Date) -> [Event] {
        guard let d = FileManager.default.contents(atPath: path),
              let l = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [] }
        return order(l.enumerated().map { i, e in
            let s = now.addingTimeInterval((e["in"] as? Double ?? 0) * 60)
            return Event(id: "\(i)", title: e["title"] as? String ?? "", start: s, end: s.addingTimeInterval((e["mins"] as? Double ?? 30) * 60),
                         allDay: e["allDay"] as? Bool ?? false, color: e["color"] as? [Double] ?? [0.4, 0.7, 1], link: nil)
        })
    }
}
