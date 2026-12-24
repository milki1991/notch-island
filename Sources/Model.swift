import AppKit
import Combine
import SwiftUI

final class Model: ObservableObject {
    @Published var agents: [Agent] = []
    @Published var track: Track?
    @Published var art: NSImage?
    @Published var tint = NSColor.white
    @Published private(set) var musicLive = false   // playing, or paused a moment ago
    @Published var battery: Battery?
    @Published var events: [Event] = []
    @Published var calendarOn = false
    @Published var repliesOn = ReplyWatcher.allowed
    @Published var customizing = false
    @Published private(set) var prefs = Prefs()
    private var all: [Agent] = []
    @Published var isOpen = false { didSet { if !isOpen { customizing = false } else if !oldValue { slowRefresh() } } }
    @Published var peek: Agent?
    @Published var notice: Notice?
    @Published var now = Date()
    @Published var front: String?   // bundle id of the app in use
    @Published var notch = CGSize(width: 180, height: 32)

    let music = Music()
    let calendar = CalendarFeed()
    let tray = Tray()
    var openSetup: () -> Void = {}
    private var watch: AnyCancellable?

    private let reader = AgentReader()
    private let queue = DispatchQueue(label: "agents", qos: .utility)
    private var reading = false
    private var ticks = 0
    private var finished: [String: Date] = [:]
    private var peekID = 0
    private let banners = BannerWatcher()
    private var noticeID = 0
    private var pauseID = 0

    func start() {
        watch = tray.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }   // it changes the notch size
        music.onChange = { [weak self] in self?.setTrack($0) }
        music.onArt = { [weak self] in self?.setArt($1, for: $0) }
        music.start()
        calendar.onChange = { [weak self] in self?.slowRefresh() }
        calendar.start()
        if Setup.done, shows(.event), calendar.undecided { calendar.request { [weak self] in self?.slowRefresh() } }
        // Just launched, the frontmost app can be this one; the menu bar still belongs to the app in use.
        front = NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let self, let id = app?.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
            self.front = id
            if let p = self.peek, self.inUse(p) { self.peek = nil }
            if self.shows(.quietInFront), self.notice?.bundle == id { self.notice = nil }
        }
        tick()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
    }

    func setTrack(_ new: Track?) {
        guard new != track else { return }
        let old = track
        track = new
        pauseID += 1
        if let new, new.playing { musicLive = true }
        else if new == nil { musicLive = false }
        else {
            // Let the bars settle before the notch closes over them.
            let id = pauseID
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                if self?.pauseID == id { self?.musicLive = false }
            }
        }
        guard let new else { art = nil; tint = .white; return }
        let sameSong = old?.app == new.app && old?.title == new.title && old?.artist == new.artist
        if !sameSong || art == nil || old?.cover != new.cover, shows(.music) {
            if old?.app != new.app { art = nil; tint = .white }
            music.fetchArt(for: new)
        }
    }
    func setArt(_ image: NSImage?, for t: Track) {
        guard t.app == track?.app, t.title == track?.title, t.artist == track?.artist else { return }   // already on the next song
        art = image
        tint = image.map(accent) ?? .white
    }

    private func tick() {
        if ticks % 30 == 0 { slowRefresh() }
        ticks += 1
        if isOpen || !active.isEmpty { now = Date() }
        guard !reading else { return }
        reading = true
        let apps = prefs.apps, wantsNotices = shows(.notices)
        queue.async { [weak self] in
            guard let self else { return }
            let notices = wantsNotices ? self.banners.fresh(apps.filter(\.on)) : []
            let found = self.reader.read(apps)
            DispatchQueue.main.async { notices.forEach(self.show); self.apply(found); self.reading = false }
        }
    }

    func slowRefresh() {
        let b = readBattery()
        if b != battery { battery = b }
        calendarOn = calendar.granted
        if !tray.draggingOut { tray.refresh() }
        if repliesOn != ReplyWatcher.allowed { repliesOn = ReplyWatcher.allowed }
        let e = shows(.event) ? calendar.upcoming() : []
        if e != events { events = e }
    }

    func apply(_ found: [Agent]) {
        let before = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var list = found
        var news: Agent?
        for i in list.indices {
            let a = list[i], old = before[a.id]
            if a.state == .idle || (a.isApp && a.state == .unread), old?.state == .working || old?.state == .waiting {
                finished[a.id] = Date()
                if a.since.timeIntervalSince(old!.since) > 5 { list[i].state = .done; if news == nil, visible(list[i]), !inUse(list[i]), shows(.finished) { news = list[i] } }
            }
            if a.state != .idle { finished[a.id] = nil }
            if let f = finished[a.id], Date().timeIntervalSince(f) < 300 { list[i].state = .done }
        }
        if news == nil, shows(.finished) {
            news = list.first { visible($0) && !inUse($0) && $0.unread > (before[$0.id]?.unread ?? .max) }
        }
        // Being asked for something outranks something finishing.
        if let w = list.first(where: { visible($0) && !inUse($0) && shows(.needsYou) && $0.state == .waiting && before[$0.id] != nil && before[$0.id]?.state != .waiting }) { news = w }
        list.sort { ($0.state.rawValue, $1.since) < ($1.state.rawValue, $0.since) }
        all = list
        refilter()
        if let news, !isOpen { announce(news) }
    }

    // MARK: What the user chose to show

    func shows(_ item: Item) -> Bool { prefs.on.contains(item) }

    func set(_ item: Item, _ value: Bool, ask: Bool = true) {
        prefs.set(item, value)
        refilter()
        if item == .music, value, art == nil, let track { music.fetchArt(for: track) }   // it started while Music was off
        if item == .event {
            slowRefresh()
            if value, ask, !calendar.granted { calendar.request { [weak self] in self?.slowRefresh() } }
        }
    }
    func setApp(_ a: AIApp, _ on: Bool) { prefs.setApp(a.bundle, on); refilter() }
    func chooseApps() { AIApp.choose { [weak self] in self?.addApps($0) } }
    func addApps(_ a: [AIApp]) { prefs.add(a); refilter() }
    func hide(_ a: Agent) { prefs.hide(a.id); refilter() }
    func unhideAll() { prefs.unhideAll(); refilter() }

    private func visible(_ a: Agent) -> Bool {
        (a.item == .claude ? shows(.claude) : prefs.follows(a.isApp ? a.bundle : a.iconBundle)) && !prefs.hidden.contains(a.id) && (a.state != .idle || shows(.idle))
    }
    /// You can already see it, so the closed notch stays out of the way.
    func inUse(_ a: Agent) -> Bool { shows(.quietInFront) && a.bundle != nil && a.bundle == front }

    private func refilter() {
        let list = all.filter(visible)
        if list != agents { agents = list }
        if let p = peek, !visible(p) { peek = nil }
    }

    func show(_ n: Notice) {
        guard shows(.notices), prefs.follows(n.bundle), !isOpen, !(shows(.quietInFront) && n.bundle == front) else { return }
        peek = nil
        notice = n
        noticeID += 1
        let id = noticeID
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            if self?.noticeID == id { self?.notice = nil }
        }
    }
    var alerting: Bool { peek != nil || notice != nil }

    private func announce(_ a: Agent) {
        if notice?.bundle == a.iconBundle { return }   // its own notification says more
        notice = nil
        peek = a
        peekID += 1
        let id = peekID
        DispatchQueue.main.asyncAfter(deadline: .now() + (a.state == .waiting ? 8 : 5)) { [weak self] in
            if self?.peekID == id { self?.peek = nil }
        }
    }

    /// What the open list counts.
    var active: [Agent] { agents.filter { $0.state == .waiting || $0.state == .working } }
    var waiting: Int { agents.filter { $0.state == .waiting }.count }
    var unread: Int { agents.reduce(0) { $0 + $1.unread } }
    /// What the closed notch shows: the same, minus the app you are using.
    var closed: [Agent] { agents.filter { $0.state.rawValue <= AgentState.unread.rawValue && !inUse($0) } }
    /// One icon per busy agent, at most three. Different apps come before a second one from the same app.
    var stack: [Agent] {
        let busy = closed.filter { $0.state != .unread }, pool = busy.isEmpty ? closed : busy
        var seen = Set<String>()
        let firsts = pool.filter { seen.insert($0.iconBundle).inserted }
        let rest = pool.filter { a in !firsts.contains { $0.id == a.id } }
        return Array((firsts + rest).prefix(3))
    }
    /// Unlike the agents, music shows even while its own app is in front.
    var playing: Bool { shows(.music) && musicLive && track != nil }
    var hasWings: Bool { shows(.wings) && (!closed.isEmpty || playing) }
    /// A file is in your hand and the notch isn't already open.
    var catching: Bool { shows(.tray) && tray.incoming && !isOpen }
    var trayHeight: CGFloat { !shows(.tray) ? 0 : tray.files.isEmpty ? TrayView.empty : TrayView.full }
    var hasFooter: Bool { shows(.music) }

    // MARK: Geometry, shared by the view and the pointer check

    /// Wider when the timer and the music bars share a side.
    var wing: CGFloat {
        let icons = 42 + CGFloat(max(1, stack.count) - 1) * Self.stackStep + (stack.count > 1 ? 8 : 12)
        return max(icons, playing && !closed.isEmpty ? 66 : 54)
    }
    static let stackStep: CGFloat = 18
    var footerHeight: CGFloat { track == nil ? 52 : 64 }
    static let rowHeight: CGFloat = 48, customizeHeight: CGFloat = 266
    static let eventHeight: CGFloat = 42, dayHeight: CGFloat = 24, sectionTitle: CGFloat = 26
    var listHeight: CGFloat { agents.isEmpty ? 72 : CGFloat(min(agents.count, 5)) * Self.rowHeight }

    /// Events by day; something that began earlier counts as today.
    var days: [(day: Date, events: [Event])] {
        let c = Calendar.current, today = c.startOfDay(for: now)
        return Dictionary(grouping: events.filter { $0.end > now }) { max(today, c.startOfDay(for: $0.start)) }
            .sorted { $0.key < $1.key }.map { d in
                // Timed events first; all-day ones are background.
                (d.key, d.value.filter { !$0.allDay } + d.value.filter(\.allDay))
            }
    }
    var calendarHeight: CGFloat {
        let d = days
        return d.isEmpty ? 72 : CGFloat(d.count) * Self.dayHeight + CGFloat(d.reduce(0) { $0 + $1.events.count }) * Self.eventHeight
    }
    /// Both sections share one height, so the divider runs the full length.
    var sectionHeight: CGFloat {
        shows(.event) ? Self.sectionTitle + max(listHeight, min(calendarHeight, 5 * Self.rowHeight)) : listHeight
    }

    var size: CGSize {
        if isOpen {
            let body = customizing ? Self.customizeHeight : 6 + sectionHeight + trayHeight + (hasFooter ? footerHeight : 0) + 8
            return CGSize(width: shows(.event) ? 700 : 540, height: notch.height + body)
        }
        if catching { return CGSize(width: CatchView.size.width, height: notch.height + CatchView.size.height) }
        if notice != nil { return CGSize(width: max(400, notch.width + 2 * wing), height: notch.height + NoticeView.height) }
        if peek != nil { return CGSize(width: max(360, notch.width + 2 * wing), height: notch.height + 46) }
        return CGSize(width: notch.width + (hasWings ? 2 * wing : 0), height: notch.height)
    }
}

func elapsed(_ from: Date, _ now: Date) -> String {
    let s = max(0, Int(now.timeIntervalSince(from)))
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m" }
    if s < 86400 { return "\(s / 3600)h" }
    return "\(s / 86400)d"
}
