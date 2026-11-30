import Cocoa

// Build-time only: render the native link symbol at every macOS icon size.
let output = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let side = CGFloat(pixels)
        let tile = NSRect(x: side * 0.085, y: side * 0.085, width: side * 0.83, height: side * 0.83)
        let path = NSBezierPath(roundedRect: tile, xRadius: side * 0.185, yRadius: side * 0.185)
        let gradient = NSGradient(starting: NSColor(srgbRed: 0.17, green: 0.48, blue: 0.96, alpha: 1), ending: NSColor(srgbRed: 0.25, green: 0.30, blue: 0.81, alpha: 1))!
        gradient.draw(in: path, angle: -65)
        if let symbol = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: side * 0.47, weight: .semibold)) {
            let glyph = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
                let w = side * 0.60
                let h = w * symbol.size.height / symbol.size.width
                let bounds = NSRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h)
                symbol.draw(in: bounds)
                NSColor.white.setFill()
                NSRect(x: 0, y: 0, width: side, height: side).fill(using: .sourceIn)
                return true
            }
            glyph.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        }
        if pixels >= 32 {
            let badge = NSRect(x: side * 0.60, y: side * 0.18, width: side * 0.24, height: side * 0.24)
            NSColor(srgbRed: 0.12, green: 0.23, blue: 0.55, alpha: 1).setFill()
            NSBezierPath(ovalIn: badge).fill()
            if let link = NSImage(systemSymbolName: "link", accessibilityDescription: nil) {
                let mark = NSImage(size: badge.size, flipped: false) { r in
                    link.draw(in: r.insetBy(dx: r.width * 0.16, dy: r.height * 0.16))
                    NSColor.white.setFill(); r.fill(using: .sourceIn); return true
                }
                mark.draw(in: badge)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(output)/icon_\(size)x\(size)\(suffix).png"))
    }
}
