import AppKit
import ServiceManagement
import SwiftUI

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Without this AppKit pushes the window below the menu bar.
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }
}
final class HostView: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }
}

final class App: NSObject, NSApplicationDelegate {
    let model = Model()
    var panel: Panel!
    var setup: SetupWindow?
    var inside: Date?, outside: Date?
    let canvas = CGSize(width: 760, height: 520)
    let pinned = CommandLine.arguments.contains("--open")

    func applicationDidFinishLaunching(_ n: Notification) {
        panel = Panel(contentRect: CGRect(origin: .zero, size: canvas),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        let host = HostView(rootView: IslandView(model: model))
        host.sizingOptions = []
        let drop = DropView(frame: CGRect(origin: .zero, size: canvas))
        drop.tray = model.tray
        drop.accepts = { [weak self] in self?.model.shows(.tray) == true }
        // Show what landed; it closes again when the pointer leaves.
        drop.dropped = { [weak self] in self?.model.customizing = false; self?.model.isOpen = true }
        host.frame = drop.bounds
        host.autoresizingMask = [.width, .height]
        drop.addSubview(host)
        panel.contentView = drop
        place()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.place() }
        model.isOpen = pinned
        model.customizing = CommandLine.arguments.contains("--customize")
        model.start()
        model.openSetup = { [weak self] in self?.showSetup() }
        if !Setup.done, !pinned { showSetup() }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.trackPointer() }
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
    }

    func showSetup() {
        if setup == nil { setup = SetupWindow(model: model) { [weak self] in self?.setup = nil } }
        setup?.show()
    }
    /// Opening the app again from Finder brings back the setup, as there is no Dock icon to click.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { showSetup(); return false }

    /// The built-in display when it has a notch; otherwise a pill on the main display.
    func place() {
        let notched = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        guard let s = notched ?? NSScreen.screens.first else { return }
        var midX = s.frame.midX
        if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            model.notch = CGSize(width: r.minX - l.maxX, height: s.safeAreaInsets.top)
            midX = (l.maxX + r.minX) / 2
        } else {
            model.notch = CGSize(width: 180, height: 28)
        }
        panel.setFrame(CGRect(x: midX - canvas.width / 2, y: s.frame.maxY - canvas.height,
                              width: canvas.width, height: canvas.height), display: true)
        panel.orderFrontRegardless()
    }

    /// True while files are being dragged anywhere on screen.
    private var dragCount = NSPasteboard(name: .drag).changeCount
    private func filesInHand() -> Bool {
        let p = NSPasteboard(name: .drag)
        guard NSEvent.pressedMouseButtons & 1 == 1 else { dragCount = p.changeCount; return false }
        return model.shows(.tray) && !model.tray.draggingOut && p.changeCount != dragCount && p.types?.contains(.fileURL) == true
    }

    func trackPointer(at mouse: NSPoint = NSEvent.mouseLocation) {
        guard !pinned else { return }
        let carrying = filesInHand()
        if model.tray.incoming != carrying { model.tray.incoming = carrying }
        if model.tray.draggingOut { return }
        let size = model.size, f = panel.frame
        var zone = CGRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height + 1)   // +1: at the very top edge y equals maxY, which a rect leaves out
        if model.isOpen { zone = zone.insetBy(dx: -10, dy: -10) }
        else if carrying { zone = zone.insetBy(dx: -40, dy: -30) }   // an easier target with files in hand
        let hit = zone.contains(mouse)
        let clickable = hit && (model.isOpen || model.alerting || carrying)
        if panel.ignoresMouseEvents == clickable { panel.ignoresMouseEvents = !clickable }

        if hit {
            outside = nil
            let since = inside ?? Date()
            inside = since
            // The pause keeps it shut when the pointer only passes through to a display above.
            // An alert stays an alert, so it can be clicked.
            if !carrying, !model.isOpen, !model.alerting, Date().timeIntervalSince(since) > 0.18 { model.isOpen = true }
        } else {
            inside = nil
            let since = outside ?? Date()
            outside = since
            if model.isOpen, Date().timeIntervalSince(since) > 0.25 { model.isOpen = false }
        }
    }
}

// Same as ticking "Open at login" in Customize; prints the result and exits.
// Up to version 1.1 the app was called Notch Island and kept its settings under another name.
if !UserDefaults.standard.bool(forKey: "movedSettings") {
    for (k, v) in UserDefaults.standard.persistentDomain(forName: "local.notch-island") ?? [:] { UserDefaults.standard.set(v, forKey: k) }
    UserDefaults.standard.set(true, forKey: "movedSettings")
}
if CommandLine.arguments.contains("--disable-login") {
    do { try SMAppService.mainApp.unregister() } catch { print("error: \(error.localizedDescription)") }
    print("login status: \(SMAppService.mainApp.status.rawValue) (0 = off)")
    exit(0)
}
if CommandLine.arguments.contains("--enable-login") {
    do { try SMAppService.mainApp.register() } catch { print("error: \(error.localizedDescription)") }
    print("login status: \(SMAppService.mainApp.status.rawValue) (1 = enabled, 2 = needs approval)")
    exit(0)
}

// Two copies would draw over each other, so the one opened last takes over.
if ProcessInfo.processInfo.environment["NOTCH_HOME"] == nil, !CommandLine.arguments.contains("--open") {
    for id in [Bundle.main.bundleIdentifier, "local.notch-island"].compactMap({ $0 }) {
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: id) where other != .current { other.terminate() }
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
