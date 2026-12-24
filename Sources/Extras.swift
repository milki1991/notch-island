import AppKit
import EventKit
import IOKit.ps

struct Track: Equatable { var app: String; var title: String; var artist: String; var playing: Bool }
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

/// Spotify and Apple Music announce track changes, so showing them needs no permission.
/// The buttons do: macOS asks the first time one is pressed.
final class Music {
    /// Spotify if it is installed, otherwise Apple Music.
    static var preferred: (name: String, bundle: String, url: URL)? {
        for name in ["Spotify", "Music"] {
            if let b = apps[name], let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) { return (name, b, u) }
        }
        return nil
    }
    var onChange: ((Track?) -> Void)?
    var onArt: ((Track, NSImage?) -> Void)?
    static let apps = ["Spotify": "com.spotify.client", "Music": "com.apple.Music"]

    func start() {
        let c = DistributedNotificationCenter.default()
        for (note, app) in [("com.spotify.client.PlaybackStateChanged", "Spotify"), ("com.apple.Music.playerInfo", "Music")] {
            c.addObserver(forName: .init(note), object: nil, queue: .main) { [weak self] n in
                let i = n.userInfo ?? [:]
                let state = i["Player State"] as? String ?? "Stopped"
                guard state != "Stopped", let title = i["Name"] as? String else { self?.onChange?(nil); return }
                self?.onChange?(Track(app: app, title: title, artist: i["Artist"] as? String ?? "", playing: state == "Playing"))
            }
        }
        // A player that quits doesn't always say it stopped.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            if Self.apps.values.contains(id ?? "") { self?.onChange?(nil) }
        }
        for (app, bundle) in Self.apps where running(bundle) && allowed(bundle) { query(app) }
    }

    func send(_ command: String, to app: String) {
        guard let bundle = Self.apps[app], running(bundle) else { return }
        osascript("tell application \"\(app)\" to \(command)") { _ in }
    }

    /// Asks the player for the cover. macOS checks with you the first time, as for the buttons.
    func fetchArt(for t: Track) {
        guard let bundle = Self.apps[t.app], running(bundle) else { return }
        if t.app == "Spotify" {
            osascript("tell application \"Spotify\" to artwork url of current track") { [weak self] out in
                guard let u = URL(string: out.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme == "https",
                      let h = u.host, h.hasSuffix(".scdn.co") || h.hasSuffix(".spotifycdn.com") else { return }
                URLSession.shared.dataTask(with: u) { data, _, _ in
                    let image = data.flatMap(NSImage.init(data:))
                    DispatchQueue.main.async { self?.onArt?(t, image) }
                }.resume()
            }
        } else {
            osascript("tell application \"Music\" to get raw data of artwork 1 of current track") { [weak self] out in
                self?.onArt?(t, Self.image(fromAppleScript: out))
            }
        }
    }
    /// osascript prints binary data as «data tdta89504E47…».
    static func image(fromAppleScript out: String) -> NSImage? {
        guard let r = out.range(of: "«data ") else { return nil }
        let hex = Array(out[r.upperBound...].dropFirst(4).prefix { $0.isHexDigit }.utf8)
        var data = Data(capacity: hex.count / 2)
        func v(_ c: UInt8) -> UInt8 { c < 58 ? c - 48 : (c | 32) - 87 }
        for i in stride(from: 0, to: hex.count - 1, by: 2) { data.append(v(hex[i]) << 4 | v(hex[i + 1])) }
        return NSImage(data: data)
    }

    private func query(_ app: String) {
        osascript("tell application \"\(app)\" to if player state is not stopped then return (player state as text) & linefeed & (name of current track) & linefeed & (artist of current track)") { [weak self] out in
            let p = out.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if p.count >= 3 { self?.onChange?(Track(app: app, title: p[1], artist: p[2], playing: p[0] == "playing")) }
        }
    }

    private func running(_ bundle: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }
    private func allowed(_ bundle: String) -> Bool {
        let t = NSAppleEventDescriptor(bundleIdentifier: bundle)
        return AEDeterminePermissionToAutomateTarget(t.aeDesc, typeWildCard, typeWildCard, false) == noErr
    }
    private func osascript(_ source: String, done: @escaping (String) -> Void) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", source]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        // Read while it runs: a cover is bigger than the pipe holds.
        DispatchQueue.global(qos: .utility).async {
            let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            DispatchQueue.main.async { done(out) }
        }
    }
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
