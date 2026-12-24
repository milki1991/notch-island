import AppKit

struct Track: Equatable {
    var app: String, title: String, artist: String, playing: Bool
    var bundle = ""   // whose icon to show, and who gets the buttons
    var cover = ""    // changes when a better cover arrives
}

/// Follows whatever macOS says is playing, so any music app works without a permission. Browsers are
/// left out: a video or a call in a tab is not music. Spotify and Apple Music also announce their songs,
/// which covers the time a browser has macOS's attention, or a macOS update that closes the first way off.
final class Music {
    enum Command: Int { case toggle = 2, next = 4, previous = 5
        var script: String { self == .toggle ? "playpause" : self == .next ? "next track" : "previous track" }
    }
    var onChange: ((Track?) -> Void)?
    var onArt: ((Track, NSImage?) -> Void)?
    static let apps = ["Spotify": "com.spotify.client", "Music": "com.apple.Music"]
    private var watcher: Process?
    private var system = false, asked = 0, restarts = 0, started = Date()
    private var browserHasIt = false
    private var current: Track?, announced: Track?   // shown now, and last said by Spotify or Apple Music
    private var direct: Bool { !system || browserHasIt }   // talk to the player itself

    /// The player used last, then Spotify, then Apple Music.
    static var preferred: (name: String, bundle: String, url: URL)? {
        for b in [UserDefaults.standard.string(forKey: "lastPlayer"), apps["Spotify"], apps["Music"]].compactMap({ $0 }) {
            if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) { return (name(b), b, u) }
        }
        return nil
    }
    static func name(_ bundle: String) -> String {
        if let known = apps.first(where: { $0.value == bundle }) { return known.key }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)?.deletingPathExtension().lastPathComponent ?? ""
    }
    private static let browsers: Set<String> = Set(NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!)
        .compactMap { Bundle(url: $0)?.bundleIdentifier })

    func start() { announcements(); watchSystem() }

    private func show(_ t: Track?) { current = t; onChange?(t) }

    // MARK: Any player

    /// macOS answers this question only for its own programs, so osascript asks it.
    private static let load = "ObjC.import('Foundation'); $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load; const R = $.NSClassFromString('MRNowPlayingRequest');"
    private static let watch = load + """
    ObjC.import('unistd');
    function look() {
      const p = R.localNowPlayingPlayerPath, i = R.localNowPlayingItem;
      if (p.isNil() || i.isNil()) return {};
      const d = i.nowPlayingInfo, g = k => ObjC.unwrap(d.objectForKey('kMRMediaRemoteNowPlayingInfo' + k)) || '';
      if (!g('Title')) return {};
      return { bundle: ObjC.unwrap(p.client.parentApplicationBundleIdentifier) || ObjC.unwrap(p.client.bundleIdentifier) || '',
               title: '' + g('Title'), artist: '' + g('Artist'), playing: !!R.localIsPlaying, cover: '' + g('ArtworkIdentifier') };
    }
    function run() {
      const out = $.NSFileHandle.fileHandleWithStandardOutput, parent = $.getppid();
      let last = '';
      while ($.getppid() == parent) {
        const s = JSON.stringify(look());
        if (s != last) { last = s; out.writeData($(s + '\\n').dataUsingEncoding(4)); }
        $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.7));
      }
    }
    """
    private struct Line: Decodable { var bundle: String?, title: String?, artist: String?, playing: Bool?, cover: String? }

    private func watchSystem() {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-l", "JavaScript", "-e", Self.watch]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        watcher = p
        started = Date()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var rest = Data()
            while case let d = pipe.fileHandleForReading.availableData, !d.isEmpty {
                rest.append(d)
                while let end = rest.firstIndex(of: 10) {
                    let line = try? JSONDecoder().decode(Line.self, from: rest[rest.startIndex..<end])
                    rest = Data(rest[(end + 1)...])
                    if let line { DispatchQueue.main.async { self?.heard(line) } }
                }
            }
            DispatchQueue.main.async { self?.watcherEnded() }
        }
    }
    private func heard(_ l: Line) {
        system = true
        guard let title = l.title, let bundle = l.bundle, !bundle.isEmpty else { browserHasIt = false; show(nil); return }
        browserHasIt = Self.browsers.contains(bundle)
        if browserHasIt {
            // Keep the music app's own song, if it has one.
            if let c = current, c.bundle != announced?.bundle { show(announced) }
            else if current == nil, let announced { show(announced) }
            return
        }
        UserDefaults.standard.set(bundle, forKey: "lastPlayer")
        let t = Track(app: Self.name(bundle), title: title, artist: l.artist ?? "", playing: l.playing ?? false, bundle: bundle, cover: l.cover ?? "")
        announced = Self.apps.values.contains(bundle) ? t : announced
        show(t)
    }
    private func watcherEnded() {
        watcher = nil
        restarts = Date().timeIntervalSince(started) > 600 ? 1 : restarts + 1
        guard system, restarts < 5 else { system = false; show(announced); return }   // nothing else would clear an old song
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.watchSystem() }
    }

    func send(_ c: Command, to t: Track) {
        guard !direct else {
            if Self.apps[t.app] != nil, running(t.bundle) { run("/usr/bin/osascript", ["-e", "tell application \"\(t.app)\" to \(c.script)"]) { _ in } }
            return
        }
        // Only if that player is still the one playing.
        let js = Self.load + """
        function run(a) {
          const c = R.localNowPlayingPlayerPath.client;
          if ((ObjC.unwrap(c.parentApplicationBundleIdentifier) || ObjC.unwrap(c.bundleIdentifier)) != a[0]) return;
          ObjC.bindFunction('MRMediaRemoteSendCommand', ['bool', ['int', 'id']]);
          $.MRMediaRemoteSendCommand(+a[1], $());
        }
        """
        run("/usr/bin/osascript", ["-l", "JavaScript", "-e", js, t.bundle, "\(c.rawValue)"]) { _ in }
    }

    func fetchArt(for t: Track) {
        asked += 1
        let id = asked
        guard !direct, let lib = Bundle.main.privateFrameworksURL?.appendingPathComponent("cover.dylib").path else { askPlayer(t); return }
        systemArt(lib) { [weak self] image in
            guard let self, self.asked == id else { return }
            if let image { self.onArt?(t, image); return }
            // The cover often arrives a moment after the song.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard self.asked == id else { return }
                self.systemArt(lib) { image in
                    guard self.asked == id else { return }
                    if image == nil, Self.apps[t.app] != nil { self.askPlayer(t) } else { self.onArt?(t, image) }
                }
            }
        }
    }
    private func systemArt(_ lib: String, _ done: @escaping (NSImage?) -> Void) {
        let perl = "use DynaLoader; my $l = DynaLoader::dl_load_file($ARGV[0], 0) or exit 1; my $s = DynaLoader::dl_find_symbol($l, 'cover') or exit 1; DynaLoader::dl_install_xsub('main::cover', $s); main::cover();"
        run("/usr/bin/perl", ["-e", perl, lib]) { done(NSImage(data: $0)) }
    }

    // MARK: Spotify and Apple Music only

    private func announcements() {
        let c = DistributedNotificationCenter.default()
        for (note, app) in [("com.spotify.client.PlaybackStateChanged", "Spotify"), ("com.apple.Music.playerInfo", "Music")] {
            c.addObserver(forName: .init(note), object: nil, queue: .main) { [weak self] n in
                let i = n.userInfo ?? [:]
                let state = i["Player State"] as? String ?? "Stopped"
                guard let self else { return }
                if state != "Stopped", let title = i["Name"] as? String {
                    var t = Track(app: app, title: title, artist: i["Artist"] as? String ?? "", playing: state == "Playing", bundle: Self.apps[app]!)
                    if let c = self.current, c.title == t.title, c.artist == t.artist { t.cover = c.cover }   // keep the cover it has
                    self.announced = t
                } else if self.announced?.app == app { self.announced = nil }
                if self.direct { self.show(self.announced) }
            }
        }
        // A player that quits doesn't always say it stopped.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            guard let self, let id, id == self.announced?.bundle else { return }
            self.announced = nil
            if self.direct { self.show(nil) }
        }
    }
    /// macOS checks with you the first time.
    private func askPlayer(_ t: Track) {
        guard Self.apps[t.app] != nil, running(t.bundle) else { onArt?(t, nil); return }
        let spotify = t.app == "Spotify"
        run("/usr/bin/osascript", ["-e", spotify ? "tell application \"Spotify\" to artwork url of current track"
                                                 : "tell application \"Music\" to get raw data of artwork 1 of current track"]) { [weak self] d in
            let out = String(decoding: d, as: UTF8.self)
            guard spotify else { self?.onArt?(t, Self.image(fromAppleScript: out)); return }
            guard let u = URL(string: out.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme == "https",
                  let h = u.host, h.hasSuffix(".scdn.co") || h.hasSuffix(".spotifycdn.com") else { self?.onArt?(t, nil); return }   // a local file has no cover
            URLSession.shared.dataTask(with: u) { data, _, _ in
                let image = data.flatMap(NSImage.init(data:))
                DispatchQueue.main.async { self?.onArt?(t, image) }
            }.resume()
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

    private func running(_ bundle: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }
    private func run(_ tool: String, _ args: [String], done: @escaping (Data) -> Void) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { done(Data()); return }
        // Read while it runs: a cover is bigger than the pipe holds.
        DispatchQueue.global(qos: .utility).async {
            let out = pipe.fileHandleForReading.readDataToEndOfFile()
            DispatchQueue.main.async { done(out) }
        }
    }
}
