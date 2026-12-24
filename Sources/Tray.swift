import AppKit
import QuickLookThumbnailing
import SwiftUI

struct TrayFile: Identifiable, Equatable {
    var url: URL
    var bookmark: Data   // follows the file if it is renamed or moved
    var id: String { url.path }
}

/// Points at files and never copies, moves or deletes them.
final class Tray: ObservableObject {
    @Published private(set) var files: [TrayFile] = []
    @Published var incoming = false      // files are being dragged somewhere on screen
    @Published var over = false          // and are above the notch right now
    @Published var draggingOut = false
    private let store = UserDefaults.standard

    init() {
        files = (store.array(forKey: "tray") as? [Data] ?? []).compactMap(Self.resolve)
    }
    private static func resolve(_ d: Data) -> TrayFile? {
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: d, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale) else { return nil }
        return TrayFile(url: u, bookmark: stale ? (try? u.bookmarkData()) ?? d : d)
    }
    static func urls(on p: NSPasteboard) -> [URL] {
        p.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    @discardableResult func add(_ urls: [URL]) -> Bool {
        var added = files
        for u in urls.map(\.standardizedFileURL) where !added.contains(where: { $0.url.path == u.path }) {
            if let b = try? u.bookmarkData() { added.append(TrayFile(url: u, bookmark: b)) }
        }
        guard !urls.isEmpty else { return false }
        save(added)
        return true
    }
    func remove(_ f: TrayFile) { save(files.filter { $0.id != f.id }) }
    func clear() { save([]) }
    /// Follows renames and lets go of files that were deleted. A disconnected drive is not a deletion.
    func refresh() {
        guard !files.isEmpty else { return }
        save(files.compactMap { f in
            guard let now = Self.resolve(f.bookmark) else { return f.url.path.hasPrefix("/Volumes/") ? f : nil }
            if now.url.path.contains("/.Trash/") { return nil }
            return FileManager.default.fileExists(atPath: now.url.path) || now.url.path.hasPrefix("/Volumes/") ? now : nil
        })
    }
    private func save(_ new: [TrayFile]) {
        guard new != files else { return }
        files = new
        store.set(new.map(\.bookmark), forKey: "tray")
    }
}

/// Sits behind the notch and takes files dropped anywhere on it.
final class DropView: NSView {
    var tray: Tray?, accepts: () -> Bool = { true }, dropped: () -> Void = {}
    override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { nil }

    private func op(_ i: NSDraggingInfo) -> NSDragOperation {
        accepts() && tray?.draggingOut == false && i.draggingPasteboard.types?.contains(.fileURL) == true ? .copy : []
    }
    override func draggingEntered(_ i: NSDraggingInfo) -> NSDragOperation {
        let o = op(i)
        tray?.over = o != []
        return o
    }
    override func draggingExited(_ i: NSDraggingInfo?) { tray?.over = false }
    override func draggingEnded(_ i: NSDraggingInfo) { tray?.over = false }
    override func draggingUpdated(_ i: NSDraggingInfo) -> NSDragOperation { op(i) }
    override func performDragOperation(_ i: NSDraggingInfo) -> Bool {
        guard op(i) != [] else { return false }
        let ok = tray?.add(Tray.urls(on: i.draggingPasteboard)) ?? false
        if ok { dropped() }
        return ok
    }
}

/// What the notch becomes from the moment you grab a file until you let go.
struct CatchView: View {
    @ObservedObject var tray: Tray
    static let size = CGSize(width: 380, height: 92)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let landed = State(initialValue: false)
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: tray.over ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 22, weight: .medium))
                .symbolEffect(.bounce, options: .nonRepeating, value: landed.wrappedValue)
            VStack(alignment: .leading, spacing: 2) {
                Text(tray.over ? "Let go to keep it here" : "Drop here to keep it handy").font(.system(size: 13, weight: .semibold))
                if !tray.files.isEmpty {
                    Text("\(tray.files.count) already in the tray").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.62))
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(tray.over ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(tray.over ? 0.8 : 0.3),
                                                            style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        }
        .scaleEffect(tray.over && !reduceMotion ? 1.02 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: tray.over)
        .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 12)
        .task {
            try? await Task.sleep(for: .milliseconds(260))
            if !reduceMotion { landed.wrappedValue = true }
        }
    }
}

struct TrayView: View {
    @ObservedObject var tray: Tray
    static let empty: CGFloat = 52, full: CGFloat = 104

    var body: some View {
        VStack(spacing: 0) {
            if tray.files.isEmpty || tray.incoming {
                HStack(spacing: 8) {
                    Image(systemName: tray.incoming ? "tray.and.arrow.down.fill" : "tray")
                    Text(tray.incoming ? "Drop to keep here" : "Drag files here to keep them handy")
                }
                .font(.system(size: 12, weight: tray.incoming ? .semibold : .regular))
                .foregroundStyle(tray.incoming ? .white : .white.opacity(0.62))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(tray.incoming ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 12))
                .padding(.vertical, 7)
                .transition(.opacity)
            } else {
                HStack {
                    Text("File tray").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.62))
                    Spacer()
                    TextButton(title: "Clear") { tray.clear() }.help("Empty the tray. Your files stay where they are.")
                }
                .frame(height: 28).padding(.trailing, -10)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) { ForEach(tray.files) { FileTile(file: $0, tray: tray).transition(.scale(scale: 0.7).combined(with: .opacity)) } }
                }
                .frame(height: 72).padding(.horizontal, -8)
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.28), value: tray.files)
        .animation(.smooth(duration: 0.2), value: tray.incoming)
    }
}

struct FileTile: View {
    var file: TrayFile, tray: Tray
    let hovering = State(initialValue: false)
    let preview = State<NSImage?>(initialValue: nil)
    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: preview.wrappedValue ?? NSWorkspace.shared.icon(forFile: file.url.path))
                .resizable().aspectRatio(contentMode: .fit).frame(width: 40, height: 40)
            Text(file.url.lastPathComponent).font(.system(size: 11)).foregroundStyle(.white).lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 6).frame(width: 84, height: 70)
        .background(.white.opacity(hovering.wrappedValue ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 12))
        .overlay { FileHandleArea(file: file, tray: tray) }
        .overlay(alignment: .topTrailing) {
            Button { tray.remove(file) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 15)).symbolRenderingMode(.palette)
                    .foregroundStyle(.black, .white).frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Remove from the tray").accessibilityLabel("Remove \(file.url.lastPathComponent) from the tray")
            .opacity(hovering.wrappedValue ? 1 : 0)
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.13)) { hovering.wrappedValue = h } }
        .help(file.url.lastPathComponent)
        .task(id: file.id) {
            let r = QLThumbnailGenerator.Request(fileAt: file.url, size: CGSize(width: 40, height: 40), scale: 2, representationTypes: .thumbnail)
            preview.wrappedValue = (try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: r))?.nsImage
        }
    }
}

/// Click opens the file; dragging takes it out as if from Finder.
struct FileHandleArea: NSViewRepresentable {
    var file: TrayFile, tray: Tray
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ v: Handle, context: Context) { v.file = file; v.tray = tray }

    final class Handle: NSView, NSDraggingSource {
        var file: TrayFile?, tray: Tray?
        private var down: NSPoint?
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { down = e.locationInWindow }
        override func mouseUp(with e: NSEvent) {
            if down != nil, let file { NSWorkspace.shared.open(file.url) }
            down = nil
        }
        override func mouseDragged(with e: NSEvent) {
            guard let d = down, let file, hypot(e.locationInWindow.x - d.x, e.locationInWindow.y - d.y) > 4 else { return }
            down = nil
            let item = NSDraggingItem(pasteboardWriter: file.url as NSURL)
            let p = convert(e.locationInWindow, from: nil)
            item.setDraggingFrame(NSRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48), contents: NSWorkspace.shared.icon(forFile: file.url.path))
            tray?.draggingOut = true   // keeps the notch open, so this view outlives the drag
            beginDraggingSession(with: [item], event: e, source: self)
        }
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation {
            c == .outsideApplication ? [.copy, .move, .link, .generic] : []
        }
        func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) {
            tray?.draggingOut = false
            // Moved means it has a new home. Copied or attached, it stays for next time.
            if operation.contains(.move), let file { tray?.remove(file) }
        }
    }
}
