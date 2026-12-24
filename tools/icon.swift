// Draws the app icon: swift tools/icon.swift <output.iconset>
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(red: 0.62, green: 0.79, blue: 0.88, alpha: 1), ending: NSColor(red: 0.16, green: 0.37, blue: 0.60, alpha: 1))!.draw(in: body, angle: -90)
    body.addClip()
    NSColor.black.setFill()
    NSBezierPath(roundedRect: NSRect(x: 212, y: 610, width: 600, height: 420), xRadius: 104, yRadius: 104).fill()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: 296, y: 700, width: 116, height: 116)).fill()
    NSColor(red: 1, green: 0.62, blue: 0.30, alpha: 1).setFill()
    for (i, h) in [64, 132, 96, 150].enumerated() {
        NSBezierPath(roundedRect: NSRect(x: 560 + i * 48, y: 758 - h / 2, width: 28, height: h), xRadius: 14, yRadius: 14).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] {
    try! draw(s).write(to: out.appendingPathComponent("icon_\(s)x\(s).png"))
    try! draw(s * 2).write(to: out.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
