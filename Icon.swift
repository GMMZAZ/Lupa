import AppKit

let directory = URL(fileURLWithPath: "build/Lupa.iconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

for dim in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = dim * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: image)!
        NSGraphicsContext.current = context
        let c = context.cgContext
        c.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        let base = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                                xRadius: 192, yRadius: 192)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -15), blur: 26, color: color(0x001240, 0.30).cgColor)
        color(0x1465FF).setFill()
        base.fill()
        c.restoreGState()
        NSGradient(colors: [color(0x273ADC), color(0x117FFF), color(0x55E0FE)])!.draw(in: base, angle: 62)
        base.lineWidth = 6
        color(0xFFFFFF, 0.30).setStroke()
        base.stroke()
        c.saveGState()
        c.setShadow(offset: CGSize(width: 6, height: -15), blur: 17, color: color(0x071866, 0.34).cgColor)
        let handle = NSBezierPath()
        handle.move(to: NSPoint(x: 594, y: 421))
        handle.line(to: NSPoint(x: 739, y: 276))
        handle.lineCapStyle = .round
        handle.lineWidth = 92
        color(0xD5F9FF).setStroke()
        handle.stroke()
        let rim = NSBezierPath(ovalIn: NSRect(x: 218, y: 322, width: 489, height: 489))
        NSGradient(starting: color(0xBCE7FF), ending: .white)!.draw(in: rim, angle: 83)
        c.restoreGState()
        let glass = NSBezierPath(ovalIn: NSRect(x: 280, y: 384, width: 365, height: 365))
        NSGradient(colors: [color(0x004AC6), color(0x008CFD), color(0x53D8F7)])!.draw(in: glass, angle: 57)
        for (i, length) in [151, 185, 102].enumerated() {
            let line = NSBezierPath(roundedRect: NSRect(x: 374, y: 615 - i * 65, width: length, height: 33),
                                    xRadius: 16, yRadius: 16)
            color(0xFFFFFF, i == 2 ? 0.75 : 0.98).setFill()
            line.fill()
        }
        NSGraphicsContext.current = nil
        let filename = "icon_\(dim)x\(dim)" + (scale == 2 ? "@2x" : "") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(filename))
    }
}

// ICNS stores each PNG as a four-character tag and a big-endian block length.
func block(_ tag: String, _ contents: Data) -> Data {
    var length = UInt32(contents.count + 8).bigEndian
    return Data(tag.utf8) + Data(bytes: &length, count: 4) + contents
}
var icons = Data()
for (tag, name) in [("icp4", "16x16"), ("icp5", "32x32"), ("icp6", "32x32@2x"),
                    ("ic07", "128x128"), ("ic08", "256x256"), ("ic09", "512x512"),
                    ("ic10", "512x512@2x"), ("ic11", "16x16@2x"), ("ic12", "32x32@2x"),
                    ("ic13", "128x128@2x"), ("ic14", "256x256@2x")] {
    let png = try Data(contentsOf: directory.appendingPathComponent("icon_\(name).png"))
    icons.append(block(tag, png))
}
try block("icns", icons).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
