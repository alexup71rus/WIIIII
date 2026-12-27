import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = size * scale
        let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: pixels)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        let background = NSBezierPath(roundedRect: NSRect(x: 82, y: 82, width: 860, height: 860), xRadius: 202, yRadius: 202)
        NSGradient(colors: [NSColor(srgbRed: 0.25, green: 0.64, blue: 1, alpha: 1),
                            NSColor(srgbRed: 0.11, green: 0.24, blue: 0.86, alpha: 1)])!.draw(in: background, angle: -72)
        NSColor.white.setFill()
        for (i, h) in [144, 310, 540, 230, 420, 158].enumerated() {
            let rect = NSRect(x: 224 + i * 102, y: 512 - h / 2, width: 66, height: h)
            NSBezierPath(roundedRect: rect, xRadius: 33, yRadius: 33).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try pixels.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(file))
    }
}
