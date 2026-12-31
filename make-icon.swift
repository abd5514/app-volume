import AppKit
// Draws the app icon: three volume sliders. Usage: swift make-icon.swift out.iconset
let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    let px = size * scale, s = CGFloat(px) / 100
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(red: 0.10, green: 0.36, blue: 0.42, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 10*s, y: 10*s, width: 80*s, height: 80*s), xRadius: 18*s, yRadius: 18*s).fill()
    for (x, knob) in [(30.0, 60.0), (50.0, 38.0), (70.0, 52.0)] {
        NSColor.white.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: NSRect(x: (x-2)*s, y: 26*s, width: 4*s, height: 48*s), xRadius: 2*s, yRadius: 2*s).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: (x-7)*s, y: (knob-7)*s, width: 14*s, height: 14*s)).fill()
    }
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder + "/" + name))
} }
