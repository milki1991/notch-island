import ServiceManagement
import SwiftUI

/// First-run setup. The example notch at the top reacts to every choice.
final class Setup: ObservableObject {
    enum Scene: Equatable { case agents, music, files, calendar, ready }
    @Published var step = 0
    @Published var forward = true
    @Published var scene = Scene.agents
    @Published var login = SMAppService.mainApp.status == .enabled
    static let steps = 5
    static var done: Bool {
        get { UserDefaults.standard.bool(forKey: "setupDone") }
        set { UserDefaults.standard.set(newValue, forKey: "setupDone") }
    }
    static var inApplications: Bool { Bundle.main.bundlePath.contains("/Applications/") }

    func go(_ d: Int) { forward = d > 0; step = min(max(step + d, 0), Self.steps - 1) }
    func setLogin(_ on: Bool) {
        let s = SMAppService.mainApp
        if on { try? s.register() } else { try? s.unregister() }
        login = s.status == .enabled
    }
}

final class SetupWindow: NSObject, NSWindowDelegate {
    let setup = Setup()
    let window: NSWindow
    private let closed: () -> Void

    init(model: Model, closed: @escaping () -> Void) {
        self.closed = closed
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 560),
                          styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = "Set up Notch Island"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        let view = NSHostingView(rootView: SetupView(model: model, setup: setup) { [weak self] in self?.window.close() })
        view.sizingOptions = []
        view.safeAreaRegions = []
        window.contentView = view
        window.setContentSize(NSSize(width: 580, height: 560))
        window.center()
    }
    func show() { NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil) }
    func windowWillClose(_ n: Notification) { Setup.done = true; closed() }
}

struct SetupView: View {
    @ObservedObject var model: Model
    @ObservedObject var setup: Setup
    var finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ExampleScreen(model: model, setup: setup).frame(height: setup.step == 0 ? 310 : 170)
            ZStack {
                page.id(setup.step).transition(reduceMotion ? .opacity : .asymmetric(
                    // The old page is gone before the new one is readable, so text never overlaps.
                    insertion: .offset(x: setup.forward ? 40 : -40).combined(with: .opacity.animation(.easeOut(duration: 0.22).delay(0.1))),
                    removal: .opacity.animation(.easeOut(duration: 0.1))))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            bar
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.88), value: setup.step)
        .frame(width: 580, height: 560)
        .ignoresSafeArea()
    }

    @ViewBuilder private var page: some View {
        switch setup.step {
        case 0: Page(title: "Welcome to Notch Island",
                     text: "See what your AI apps are doing, what's next in your calendar and what's playing, right in the notch. Setting up takes about a minute.") { Spacer(minLength: 0) }
        case 1: Page(title: "Which AI apps do you use?",
                     text: model.prefs.apps.isEmpty ? "None were found automatically. Add the ones you use." : "These were found on your Mac. Add any other app you like.") { apps }
        case 2: Page(title: "What else should it show?", text: "You can change this at any time from the gear in the notch.") { extras }
        case 3: Page(title: "Allow what you want to use", text: "Everything stays on your Mac. You can skip any of these.") { permissions }
        default: Page(title: model.isOpen ? "That's it, you've got it" : "You're all set",
                      text: "Move your pointer to the notch at the top of your screen to open it. Drag a file and it opens by itself.") { last }
        }
    }

    private var apps: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(model.prefs.apps) { a in
                    Button { model.setApp(a, !a.on) } label: {
                        HStack(spacing: 10) {
                            AppIcon(bundle: a.bundle, size: 32)
                            Text(a.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: a.on ? "checkmark.circle.fill" : "circle").font(.system(size: 17))
                                .foregroundStyle(a.on ? Color.accentColor : .secondary).contentTransition(.symbolEffect(.replace))
                        }
                        .padding(.horizontal, 10).frame(height: 50)
                        .background(Color.primary.opacity(a.on ? 0.08 : 0.03), in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(a.on ? .isSelected : [])
                }
                Button { model.chooseApps() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).frame(width: 32)
                        Text("Add another app").font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).frame(height: 50)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.prefs.apps)
        }
    }

    private var extras: some View {
        VStack(spacing: 0) {
            extra(.music, "music.note", "Music", "Album cover and controls for Spotify and Apple Music", .music)
            extra(.event, "calendar", "Calendar", "Your next events from the Calendar app", .calendar)
            extra(.tray, "tray.and.arrow.down", "File tray", "Drop files on the notch and pick them up later", .files)
            Spacer(minLength: 0)
        }
    }
    private func extra(_ item: Item, _ symbol: String, _ title: String, _ text: String, _ scene: Setup.Scene) -> some View {
        SetupRow(symbol: symbol, title: title, text: text) {
            Toggle(title, isOn: Binding(get: { model.shows(item) }, set: { on in
                model.set(item, on, ask: false)   // permission comes on the next page
                if on { setup.scene = scene }
            })).labelsHidden().toggleStyle(.switch)
        }
    }

    private var permissions: some View {
        VStack(spacing: 0) {
            SetupRow(symbol: "text.bubble", title: "Chat progress",
                     text: "Shows when an AI is replying. In the settings that open, turn on Notch Island. It only looks for the app's Stop button and the chat's title.") {
                allowed(model.repliesOn, "Open Settings") { ReplyWatcher.ask() }
            }
            if model.shows(.event) {
                SetupRow(symbol: "calendar", title: "Calendar", text: "Shows your next events. Nothing is changed or sent anywhere.") {
                    allowed(model.calendarOn, "Allow") { model.calendar.request { model.slowRefresh() } }
                }
            }
            if model.shows(.music) {
                SetupRow(symbol: "music.note", title: "Music", text: "macOS asks the first time a song plays. Choose Allow to see covers and use the controls.") { EmptyView() }
            }
            Spacer(minLength: 0)
        }
        .task { while !Task.isCancelled { model.slowRefresh(); try? await Task.sleep(for: .seconds(1)) } }
    }
    @ViewBuilder private func allowed(_ yes: Bool, _ title: String, _ action: @escaping () -> Void) -> some View {
        if yes { Label("Allowed", systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .medium)).foregroundStyle(.green) }
        else { Button(title, action: action) }
    }

    private var last: some View {
        VStack(spacing: 0) {
            SetupRow(symbol: "power", title: "Open at login",
                     text: Setup.inApplications ? "Start Notch Island when you turn on your Mac" : "Move Notch Island to your Applications folder first, then open it again.") {
                Toggle("Open at login", isOn: Binding(get: { setup.login }, set: { setup.setLogin($0) }))
                    .labelsHidden().toggleStyle(.switch).disabled(!Setup.inApplications)
            }
            Spacer(minLength: 0)
        }
    }

    private var bar: some View {
        HStack {
            Button("Back") { setup.go(-1) }.opacity(setup.step > 0 ? 1 : 0).disabled(setup.step == 0)
            Spacer()
            HStack(spacing: 6) {
                ForEach(0..<Setup.steps, id: \.self) { i in
                    Capsule().fill(Color.primary.opacity(i == setup.step ? 0.8 : 0.2)).frame(width: i == setup.step ? 18 : 6, height: 6)
                }
            }
            .accessibilityElement().accessibilityLabel("Step \(setup.step + 1) of \(Setup.steps)")
            Spacer()
            Button(setup.step == 0 ? "Get started" : setup.step == Setup.steps - 1 ? "Done" : "Continue") {
                setup.step == Setup.steps - 1 ? finish() : setup.go(1)
            }
            .transaction { $0.animation = nil }
            .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
        .controlSize(.large).padding(.horizontal, 28).frame(height: 72)
    }
}

private struct Page<Content: View>: View {
    var title: String, text: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 24, weight: .bold)).contentTransition(.opacity)
            Text(text).font(.system(size: 14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            content.padding(.top, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 32).padding(.top, 28)
    }
}

private struct SetupRow<Control: View>: View {
    var symbol: String, title: String, text: String
    @ViewBuilder var control: Control
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(text).font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.vertical, 11)
    }
}

/// A small picture of a screen whose notch acts out the current choice.
private struct ExampleScreen: View {
    @ObservedObject var model: Model
    @ObservedObject var setup: Setup
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var icons: [String] { Array(model.prefs.apps.filter(\.on).map(\.bundle).prefix(3)) }
    private var size: CGSize {
        switch setup.scene {
        case .agents, .music: return CGSize(width: 320, height: 38)
        case .files, .calendar: return CGSize(width: 340, height: 104)
        case .ready: return CGSize(width: 340, height: 74)
        }
    }
    private var open: Bool { size.height > 40 }

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.55, green: 0.72, blue: 0.82), Color(red: 0.20, green: 0.42, blue: 0.62)], startPoint: .top, endPoint: .bottom)
            ZStack(alignment: .top) {
                NotchShape(flare: 8, radius: open ? 22 : 12).fill(.black)
                content.id(setup.scene).padding(.horizontal, 22)
                    .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
            }
            .frame(width: size.width, height: size.height)
            .clipShape(NotchShape(flare: 8, radius: open ? 22 : 12))
            .shadow(color: .black.opacity(open ? 0.35 : 0), radius: 12, y: 4)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.76), value: setup.scene)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
        .task(id: setup.step) { await play() }
    }

    private func play() async {
        switch setup.step {
        case 1, 3: setup.scene = .agents
        case 4: setup.scene = .ready
        default:
            while !Task.isCancelled {
                let on: [Setup.Scene] = [.agents] + (setup.step == 0 || model.shows(.music) ? [.music] : [])
                    + (setup.step == 0 || model.shows(.event) ? [.calendar] : []) + (setup.step == 0 || model.shows(.tray) ? [.files] : [])
                let i = on.firstIndex(of: setup.scene) ?? -1
                setup.scene = on[(i + 1) % on.count]
                try? await Task.sleep(for: .seconds(2.4))
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch setup.scene {
        case .agents:
            HStack(spacing: 4) {
                if icons.isEmpty { Image(systemName: "sparkle").font(.system(size: 15, weight: .semibold)) }
                ForEach(icons, id: \.self) { AppIcon(bundle: $0, size: 22).transition(.scale(scale: 0.4).combined(with: .opacity)) }
                Spinner().scaleEffect(0.9)
                Spacer()
                Text(icons.count > 1 ? "\(icons.count)" : "2m").font(.system(size: 13, weight: .semibold)).contentTransition(.numericText())
            }
            .frame(height: 38)
            .animation(.spring(response: 0.38, dampingFraction: 0.7), value: icons)
        case .music:
            HStack {
                RoundedRectangle(cornerRadius: 6).fill(LinearGradient(colors: [.pink, .orange], startPoint: .top, endPoint: .bottom)).frame(width: 24, height: 24)
                Spacer()
                Bars(playing: true, color: .systemOrange).fixedSize()
            }
            .frame(height: 38)
        case .calendar:
            HStack(spacing: 10) {
                Capsule().fill(.cyan).frame(width: 3, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Coffee with Sam").font(.system(size: 13, weight: .semibold))
                    Text("In 25 min").font(.system(size: 12)).opacity(0.65)
                }
                Spacer()
            }
            .padding(.top, 34).frame(height: 104)
        case .files:
            Label("Drop here to keep it handy", systemImage: "tray.and.arrow.down").font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity).frame(height: 52)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                .padding(.top, 38)
        case .ready:
            Label("Ready", systemImage: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).padding(.top, 42)
        }
    }
}
