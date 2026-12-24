import AppKit
import SwiftUI

/// Bars that dance while a song plays and settle when it pauses. The movement is made up, not
/// measured from the sound, and runs in the window server, so it costs no app CPU.
struct Bars: NSViewRepresentable {
    var playing: Bool, color: NSColor, height: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let width: CGFloat = 19

    func makeNSView(context: Context) -> BarsView { BarsView(height: height) }
    func updateNSView(_ v: BarsView, context: Context) { v.set(moving: playing && !reduceMotion, playing: playing, color: color) }
    func sizeThatFits(_ p: ProposedViewSize, nsView: BarsView, context: Context) -> CGSize? { CGSize(width: Self.width, height: height) }

    final class BarsView: NSView {
        private let bars = (0..<5).map { _ in CALayer() }
        private let rest: [CGFloat] = [0.45, 0.8, 1, 0.65, 0.4]
        private var state: (moving: Bool, playing: Bool) = (false, false)
        private var full: CGFloat = 16

        init(height: CGFloat) {
            super.init(frame: CGRect(x: 0, y: 0, width: Bars.width, height: height))
            full = height
            wantsLayer = true
            for (i, b) in bars.enumerated() {
                b.frame = CGRect(x: CGFloat(i) * 4, y: height / 2 - 1.5, width: 3, height: 3)
                b.cornerRadius = 1.5
                layer?.addSublayer(b)
            }
        }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() { if window != nil { apply() } }

        func set(moving: Bool, playing: Bool, color: NSColor) {
            for b in bars where b.backgroundColor != color.cgColor { b.backgroundColor = color.cgColor }
            guard state != (moving, playing) else { return }
            state = (moving, playing)
            apply()
        }
        private func apply() {
            for (i, b) in bars.enumerated() {
                let now = b.presentation()?.bounds.height ?? b.bounds.height
                let target = state.playing ? full * rest[i] : 3
                b.removeAllAnimations()
                b.bounds.size.height = target
                if state.moving {
                    var h: [CGFloat] = (0..<9).map { _ in full * rest[i] * .random(in: 0.3...1.0) }
                    h.append(h[0])
                    let a = CAKeyframeAnimation(keyPath: "bounds.size.height")
                    a.values = h.map { max(3, $0) }
                    a.calculationMode = .cubic
                    a.duration = 2.3 + Double(i) * 0.31   // never line up again
                    a.repeatCount = .infinity
                    a.isRemovedOnCompletion = false
                    b.add(a, forKey: "dance")
                } else {
                    let a = CASpringAnimation(keyPath: "bounds.size.height")
                    a.fromValue = now; a.toValue = target; a.damping = 16; a.stiffness = 180
                    a.duration = a.settlingDuration
                    b.add(a, forKey: "settle")
                }
            }
        }
    }
}

/// The cover, or the player's icon until there is one.
struct Cover: View {
    var track: Track, art: NSImage?, size: CGFloat
    var body: some View {
        ZStack {
            if let art {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                    .id(ObjectIdentifier(art)).transition(.blurReplace)
            } else {
                AppIcon(bundle: Music.apps[track.app] ?? "", size: size).transition(.blurReplace)
            }
        }
        .frame(width: size, height: size)
        // As on iPhone, the cover sits back while paused.
        .scaleEffect(track.playing ? 1 : 0.86)
        .animation(.spring(response: 0.4, dampingFraction: 0.65), value: track.playing)
        .animation(.smooth(duration: 0.35), value: art.map(ObjectIdentifier.init))
    }
}

/// The liveliest colour in the cover, light enough to read on black.
func accent(of image: NSImage) -> NSColor {
    let n = 12
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return .white }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
    NSGraphicsContext.restoreGraphicsState()
    var best: (score: CGFloat, h: CGFloat, s: CGFloat, b: CGFloat) = (-1, 0, 0, 1)
    for x in 0..<n { for y in 0..<n {
        guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
        let score = c.saturationComponent * c.brightnessComponent
        if score > best.score { best = (score, c.hueComponent, c.saturationComponent, c.brightnessComponent) }
    } }
    return NSColor(deviceHue: best.h, saturation: best.score < 0.12 ? 0 : min(best.s, 0.6), brightness: max(best.b, 0.92), alpha: 1)
}
