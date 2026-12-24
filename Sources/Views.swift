import ServiceManagement
import SwiftUI

private let amber = Color(red: 1.0, green: 0.70, blue: 0.25)
private let mint = Color(red: 0.42, green: 0.87, blue: 0.60)
private let soft = Color.white.opacity(0.62)

/// The notch outline: flared where it meets the screen edge, rounded below.
struct NotchShape: Shape {
    var flare: CGFloat, radius: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, radius) }
        set { flare = newValue.first; radius = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let l = r.minX + flare, t = r.maxX - flare
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: l, y: r.minY + flare), control: CGPoint(x: l, y: r.minY))
        p.addLine(to: CGPoint(x: l, y: r.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: l + radius, y: r.maxY), control: CGPoint(x: l, y: r.maxY))
        p.addLine(to: CGPoint(x: t - radius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: t, y: r.maxY - radius), control: CGPoint(x: t, y: r.maxY))
        p.addLine(to: CGPoint(x: t, y: r.minY + flare))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Spins in the window server, so a long agent run costs no app CPU.
struct Spinner: NSViewRepresentable {
    var size: CGFloat = 14
    func makeNSView(context: Context) -> NSView { SpinnerView(size: size) }
    func updateNSView(_ v: NSView, context: Context) {}
    func sizeThatFits(_ p: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? { CGSize(width: size, height: size) }

    final class SpinnerView: NSView {
        private let arc = CAShapeLayer()
        init(size: CGFloat) {
            super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
            wantsLayer = true
            let box = CGRect(x: 0, y: 0, width: size, height: size)
            let ring = CGPath(ellipseIn: box.insetBy(dx: 1.5, dy: 1.5), transform: nil)
            let track = CAShapeLayer()
            for (l, c) in [(track, NSColor.white.withAlphaComponent(0.2)), (arc, NSColor.white)] {
                l.frame = box; l.path = ring; l.fillColor = nil
                l.strokeColor = c.cgColor; l.lineWidth = 2; l.lineCap = .round
                layer?.addSublayer(l)
            }
            arc.strokeEnd = 0.3
        }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() {
            guard window != nil else { return }
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0; a.toValue = -2 * Double.pi
            a.duration = 1.1; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
            arc.add(a, forKey: "spin")
        }
    }
}

/// The app's own icon, as the Dock shows it.
struct AppIcon: View {
    var bundle: String, size: CGFloat
    private static var cache: [String: NSImage] = [:]
    private static func icon(_ b: String) -> NSImage? {
        if let i = cache[b] { return i }
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) else { return nil }
        let i = NSWorkspace.shared.icon(forFile: u.path)
        i.size = NSSize(width: 64, height: 64)
        cache[b] = i
        return i
    }
    var body: some View {
        if let i = Self.icon(bundle) {
            Image(nsImage: i).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            Image(systemName: "sparkle").font(.system(size: size * 0.6)).foregroundStyle(.white).frame(width: size, height: size)
        }
    }
}

struct StateMark: View {
    var state: AgentState
    var body: some View {
        Group {
            switch state {
            case .working: Spinner()
            case .waiting: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(amber)
            case .unread: Image(systemName: "bubble.left.fill").font(.system(size: 13)).foregroundStyle(.white)
            case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(mint)
            case .idle: Color.clear
            }
        }
        .font(.system(size: 15, weight: .semibold))
        .frame(width: 18, height: 18)
    }
}

struct IslandView: View {
    @ObservedObject var model: Model
    @Namespace private var space   // carries the cover from the closed notch into the player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var flare: CGFloat { model.isOpen || model.catching ? 10 : (model.hasWings || model.alerting) ? 6 : 0 }
    /// A little give on the way out, none on the way back.
    private var motion: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : model.isOpen || model.catching || model.hasWings ? .spring(response: 0.42, dampingFraction: model.isOpen ? 0.80 : 0.72) : .spring(response: 0.34, dampingFraction: 1)
    }
    /// The shape leads and the content follows, then leaves first.
    private var swap: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: AnyTransition(.blurReplace).animation(.easeOut(duration: 0.24).delay(0.07)),
            removal: .opacity.animation(.easeOut(duration: 0.09)))
    }

    var body: some View {
        let size = model.size
        ZStack(alignment: .top) {
            NotchShape(flare: flare, radius: model.isOpen || model.catching ? 24 : model.alerting ? 18 : 10).fill(.black)
            // Laid out at its final width, so text never reflows while the shape moves.
            Group {
                if model.isOpen { OpenView(model: model, space: space).frame(width: size.width).transition(swap) }
                else if model.catching {
                    CatchView(tray: model.tray).padding(.top, model.notch.height).frame(width: size.width, height: size.height).transition(swap)
                }
                else if let n = model.notice { NoticeView(model: model, notice: n).frame(width: size.width).id(n).transition(swap) }
                else if let a = model.peek { PeekView(model: model, agent: a).frame(width: size.width).transition(swap) }
                else { Wings(model: model, space: space).transition(swap) }
            }
        }
        .frame(width: size.width + 2 * flare, height: size.height)
        .clipShape(NotchShape(flare: flare, radius: model.isOpen || model.catching ? 24 : model.alerting ? 18 : 10))
        .shadow(color: .black.opacity(model.isOpen || model.catching ? 0.45 : 0), radius: 14, y: 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(motion, value: size)
        .animation(motion, value: model.isOpen)
        .environment(\.colorScheme, .dark)
    }
}

struct Wings: View {
    @ObservedObject var model: Model
    var space: Namespace.ID
    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: model.wing)
            Spacer(minLength: 0)
            right.frame(width: model.wing)
        }
        .frame(width: model.notch.width + 2 * model.wing, height: model.notch.height)
        .opacity(model.hasWings ? 1 : 0)
    }
    @ViewBuilder private var left: some View {
        if let a = model.closed.first {
            HStack(spacing: 3) {
                HStack(spacing: 0) {
                    ForEach(model.stack) { agent in
                        AppIcon(bundle: agent.iconBundle, size: model.stack.count > 1 ? 19 : 20)
                            .frame(width: model.stack.count > 1 ? Model.stackStep : 20)
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                }
                StateMark(state: a.state).scaleEffect(0.85)
            }
            .animation(.spring(response: 0.38, dampingFraction: 0.75), value: model.stack.map(\.id))
        }
        else if model.playing, let t = model.track {
            Cover(track: t, art: model.art, size: 22).matchedGeometryEffect(id: "cover", in: space)
        }
    }
    @ViewBuilder private var right: some View {
        let first = model.closed.first
        let same = model.closed.filter { $0.state == first?.state }
        let n = first?.state == .unread ? same.reduce(0) { $0 + $1.unread } : same.count
        HStack(spacing: 5) {
            if let a = first, n > 1 || a.state == .unread { Text("\(n)") }
            else if let a = first { Text(elapsed(a.since, model.now)) }
            if model.playing, let t = model.track { Bars(playing: t.playing, color: model.tint).fixedSize() }
        }
        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
        .foregroundStyle(first?.state == .waiting ? amber : .white)
    }
}

struct PeekView: View {
    @ObservedObject var model: Model
    var agent: Agent
    var body: some View {
        Button { reveal(agent); model.peek = nil } label: {
            HStack(spacing: 10) {
                AppIcon(bundle: agent.iconBundle, size: 24)
                Text(agent.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Spacer(minLength: 8)
                Text(agent.state == .waiting ? "Needs you" : agent.state == .unread ? "\(agent.unread) unread" : "Finished")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(agent.state == .waiting ? amber : mint)
                StateMark(state: agent.state)
            }
            .lineLimit(1)
            .padding(.horizontal, 20)
            .frame(height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, model.notch.height)
    }
}

/// A notification from an AI app.
struct NoticeView: View {
    @ObservedObject var model: Model
    var notice: Notice
    var body: some View {
        Button { notice.open(); model.notice = nil } label: {
            HStack(spacing: 12) {
                AppIcon(bundle: notice.bundle, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(notice.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    if !notice.body.isEmpty { Text(notice.body).font(.system(size: 12)).foregroundStyle(soft).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).frame(height: Self.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, model.notch.height)
    }
    static let height: CGFloat = 66
}

struct OpenView: View {
    @ObservedObject var model: Model
    var space: Namespace.ID
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.customizing ? "Customize" : summary).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(model.waiting > 0 && !model.customizing ? amber : .white)
                Spacer()
                if model.shows(.battery), let b = model.battery {
                    HStack(spacing: 4) {
                        Image(systemName: b.charging ? "battery.100percent.bolt" : b.percent <= 20 ? "battery.25percent" : "battery.75percent")
                        Text("\(b.percent)%").monospacedDigit()
                    }
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(soft)
                }
                IconButton(symbol: model.customizing ? "checkmark" : "gearshape.fill",
                           label: model.customizing ? "Done" : "Customize") { model.customizing.toggle() }
            }
            .padding(.leading, 20).padding(.trailing, 12)
            .frame(height: model.notch.height)

            if model.customizing { CustomizeView(model: model) } else { content }
        }
    }
    @ViewBuilder private var content: some View {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if model.shows(.event) { SectionTitle(title: "AI agents") }
                    agents
                }
                .frame(maxWidth: .infinity)
                if model.shows(.event) {
                    Rectangle().fill(.white.opacity(0.1)).frame(width: 1).padding(.vertical, 6)
                    VStack(spacing: 0) {
                        SectionTitle(title: "Calendar")
                        CalendarList(model: model)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: model.sectionHeight)
            .padding(.horizontal, 8).padding(.top, 6)

            if model.shows(.tray) {
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.horizontal, 20)
                TrayView(tray: model.tray).frame(height: model.trayHeight - 1).padding(.horizontal, 20)
            }
            if model.hasFooter {
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.horizontal, 20)
                Footer(model: model, space: space).frame(height: model.footerHeight - 1).padding(.horizontal, 20)
            }
    }
    @ViewBuilder private var agents: some View {
        if model.agents.isEmpty {
            Text(model.prefs.hidden.isEmpty ? "No agents to show. Running sessions appear here."
                 : "No agents to show. Some sessions are hidden; bring them back in Customize.")
                .font(.system(size: 12)).foregroundStyle(soft).multilineTextAlignment(.center)
                .padding(.horizontal, 16).frame(maxWidth: 320, maxHeight: .infinity)
        } else {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) { ForEach(model.agents) { a in AgentRow(agent: a, now: model.now) { model.hide(a) }.transition(.opacity) } }
                    .animation(.smooth(duration: 0.3), value: model.agents.map { "\($0.id)\($0.state.rawValue)" })
            }
            .scrollDisabled(model.agents.count <= 5)
        }
    }
    private var summary: String {
        if model.waiting > 0 { return model.waiting == 1 ? "1 needs you" : "\(model.waiting) need you" }
        let n = model.active.count
        return n > 0 ? "\(n) working" : model.unread > 0 ? "\(model.unread) unread" : "All quiet"
    }
}

struct AgentRow: View {
    var agent: Agent
    var now: Date
    var hide: () -> Void
    let hovering = State(initialValue: false)
    private var hover: Bool { hovering.wrappedValue }
    var body: some View {
        Button { reveal(agent) } label: {
            HStack(spacing: 12) {
                AppIcon(bundle: agent.iconBundle, size: 30).opacity(agent.state == .idle ? 0.7 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.name).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(agent.state == .idle ? .white.opacity(0.75) : .white)
                    Text(line).font(.system(size: 11.5)).foregroundStyle(agent.state == .waiting ? amber : soft)
                }
                Spacer(minLength: 12)
                HStack(spacing: 6) {
                    Text(agent.isApp && agent.state != .working ? "" : elapsed(agent.since, now))
                        .font(.system(size: 11.5)).monospacedDigit().foregroundStyle(soft)
                    if agent.state != .idle { StateMark(state: agent.state).transition(.opacity) }
                }
                .opacity(hover ? 0 : 1)
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: Model.rowHeight)
            .background(.white.opacity(hover ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(agent.name)")
        .overlay(alignment: .trailing) {
            IconButton(symbol: "eye.slash", label: "Hide from the notch", action: hide)
                .padding(.trailing, 8).opacity(hover ? 1 : 0)
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.13)) { hovering.wrappedValue = h } }
    }
    private var line: String {
        if agent.isApp { return agent.state == .done ? "Finished replying" : agent.detail ?? "" }
        switch agent.state {
        case .unread: return agent.detail ?? ""
        case .waiting: return "Needs you" + (agent.detail.map { ": \($0)" } ?? "")
        case .working: return agent.detail ?? "\(agent.source) is working"
        case .done: return "Finished in \(agent.folder)"
        case .idle: return "\(agent.source), idle in \(agent.folder)"
        }
    }
}

struct Footer: View {
    @ObservedObject var model: Model
    var space: Namespace.ID
    var body: some View {
        HStack(spacing: 16) {
            if !model.shows(.music) { EmptyView() }
            else if let t = model.track {
                HStack(spacing: 4) {
                    Cover(track: t, art: model.art, size: 42).matchedGeometryEffect(id: "cover", in: space)
                        .padding(.trailing, 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        Text(t.artist).font(.system(size: 11)).foregroundStyle(soft)
                    }
                    .lineLimit(1)
                    .id(t.title + t.artist).transition(.blurReplace)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Bars(playing: t.playing, color: model.tint, height: 20).fixedSize().padding(.trailing, 10)
                    IconButton(symbol: "backward.fill", label: "Previous") { model.music.send(.previous, to: t) }
                    IconButton(symbol: t.playing ? "pause.fill" : "play.fill", label: "Play or pause") { model.music.send(.toggle, to: t) }
                    IconButton(symbol: "forward.fill", label: "Next") { model.music.send(.next, to: t) }
                }
                .animation(.smooth(duration: 0.35), value: t.title + t.artist)
            } else {
                if let p = Music.preferred { OpenPlayer(name: p.name, bundle: p.bundle, url: p.url) }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Shown while nothing plays: one click to the player.
struct OpenPlayer: View {
    var name: String, bundle: String, url: URL
    let hovering = State(initialValue: false)
    var body: some View {
        Button { NSWorkspace.shared.openApplication(at: url, configuration: .init()) } label: {
            HStack(spacing: 10) {
                AppIcon(bundle: bundle, size: 30)
                Text("Open \(name)").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white)
            }
            .padding(.leading, 6).padding(.trailing, 12).frame(height: 40)
            .background(.white.opacity(hovering.wrappedValue ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Open \(name)")
        .onHover { h in withAnimation(.easeOut(duration: 0.13)) { hovering.wrappedValue = h } }
        .padding(.leading, -6)   // lines the icon up with the rows above
    }
}

struct SectionTitle: View {
    var title: String
    var body: some View {
        Text(title).font(.system(size: 11.5)).foregroundStyle(soft)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
            .frame(height: Model.sectionTitle)
    }
}

struct CalendarList: View {
    @ObservedObject var model: Model
    var body: some View {
        if !model.calendarOn {
            VStack(spacing: 6) {
                Text("Your next events appear here once you allow access.")
                    .font(.system(size: 12)).foregroundStyle(soft).multilineTextAlignment(.center)
                TextButton(title: "Allow calendar access") { model.calendar.request { model.slowRefresh() } }
            }
            .padding(.horizontal, 16).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.days.isEmpty {
            Text("Nothing in the next 7 days").font(.system(size: 12)).foregroundStyle(soft)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(model.days, id: \.day) { d in
                        Text(name(d.day)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
                            .frame(height: Model.dayHeight)
                        ForEach(d.events) { EventRow(event: $0, now: model.now) }
                    }
                }
            }
        }
    }
    private func name(_ d: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(d) { return "Today" }
        if c.isDateInTomorrow(d) { return "Tomorrow" }
        return d.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }
}

struct EventRow: View {
    var event: Event
    var now: Date
    let hovering = State(initialValue: false)
    private var isNow: Bool { !event.allDay && event.start <= now }
    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Capsule().fill(Color(red: event.color[0], green: event.color[1], blue: event.color[2])).frame(width: 3, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text(time).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(isNow ? mint : soft)
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .padding(.horizontal, 12).frame(height: Model.eventHeight)
            .background(.white.opacity(hovering.wrappedValue ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { h in withAnimation(.easeOut(duration: 0.13)) { hovering.wrappedValue = h } }.help("Open in Calendar")
    }
    private var time: String {
        if event.allDay { return "All day" }
        let s = event.start.formatted(date: .omitted, time: .shortened), e = event.end.formatted(date: .omitted, time: .shortened)
        if isNow { return "Now, until \(e)" }
        let mins = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        return mins <= 60 ? "In \(mins) min, \(s) – \(e)" : "\(s) – \(e)"
    }
    private func open() {
        if let l = event.link, let u = URL(string: l), NSWorkspace.shared.open(u) { return }
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.open(u) }
    }
}

struct CustomizeView: View {
    @ObservedObject var model: Model
    let login = State(initialValue: SMAppService.mainApp.status == .enabled)
    let problem = State<String?>(initialValue: nil)

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("AI apps").font(.system(size: 11.5)).foregroundStyle(soft).padding(.leading, 8).padding(.bottom, 4)
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(model.prefs.apps) { a in
                                CheckRow(title: a.name, on: a.on, icon: a.bundle) { model.setApp(a, !a.on) }
                            }
                        }
                    }
                    .frame(height: min(CGFloat(model.prefs.apps.count) * 28, 140))
                    TextButton(title: "Add an app…") { model.chooseApps() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Item.groups, id: \.title) { g in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(g.title).font(.system(size: 11.5)).foregroundStyle(soft).padding(.leading, 8).padding(.bottom, 4)
                        ForEach(g.items, id: \.self) { item in
                            CheckRow(title: item.title, on: model.shows(item)) { model.set(item, !model.shows(item)) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 10)
            Spacer(minLength: 0)
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.horizontal, 8)
            HStack(spacing: 4) {
                CheckRow(title: problem.wrappedValue ?? "Open at login", on: login.wrappedValue, action: toggleLogin).fixedSize()
                Spacer()
                if !model.repliesOn { TextButton(title: "Allow chat progress") { ReplyWatcher.ask() } }
                if !model.prefs.hidden.isEmpty {
                    TextButton(title: "Show \(model.prefs.hidden.count) hidden") { model.unhideAll() }
                }
                TextButton(title: "Setup") { model.openSetup() }
                TextButton(title: "Quit") { NSApp.terminate(nil) }
            }
            .frame(height: 44)
        }
        .padding(.horizontal, 12)
        .frame(height: Model.customizeHeight)
    }
    private func toggleLogin() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } }
        catch { problem.wrappedValue = "Couldn't change login item" }
        login.wrappedValue = s.status == .enabled
    }
}

struct CheckRow: View {
    var title: String, on: Bool, icon: String? = nil
    var action: () -> Void
    let hovering = State(initialValue: false)
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 14, weight: .medium))
                    .foregroundStyle(on ? mint : .white.opacity(0.45))
                if let icon { AppIcon(bundle: icon, size: 18).opacity(on ? 1 : 0.5) }
                Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(on ? .white : soft).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 28)
            .background(.white.opacity(hovering.wrappedValue ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { h in withAnimation(.easeOut(duration: 0.13)) { hovering.wrappedValue = h } }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct TextButton: View {
    var title: String
    var action: () -> Void
    let hovering = State(initialValue: false)
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white)
                .padding(.horizontal, 10).frame(height: 28)
                .background(.white.opacity(hovering.wrappedValue ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { h in withAnimation(.easeOut(duration: 0.13)) { hovering.wrappedValue = h } }
    }
}

struct IconButton: View {
    var symbol: String, label: String
    var action: () -> Void
    let hovering = State(initialValue: false)
    private var hover: Bool { hovering.wrappedValue }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).contentTransition(.symbolEffect(.replace)).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(hover ? .white : .white.opacity(0.75))
                .frame(width: 26, height: 26)
                .background(.white.opacity(hover ? 0.14 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { h in withAnimation(.easeOut(duration: 0.13)) { hovering.wrappedValue = h } }.accessibilityLabel(label).help(label)
    }
}
