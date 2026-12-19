// Rebuild from the repository root with xcrun swift Tools/RenderIcon.swift.
import AppKit

func color(_ rgb: Int, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

func gradient(_ path: NSBezierPath, top: Int, bottom: Int) {
    NSGradient(starting: color(top), ending: color(bottom))!.draw(in: path, angle: -90)
}

func drawIcon(in context: CGContext, pixels: Int) {
    // Keep the same inset at every resolution, including the 16 pt menu size.
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 185, yRadius: 185)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 22 * scale,
                      color: color(0x05122E, alpha: 0.32).cgColor)
    NSColor.black.setFill()
    tile.fill()
    context.restoreGState()
    gradient(tile, top: 0xA2F8D6, bottom: 0x27D6AF)
    tile.addClip()
    color(0xFFFFFF, alpha: 0.21).setStroke()
    tile.lineWidth = 10
    tile.stroke()

    let ink = color(0x053B3B)
    let pivot = NSPoint(x: 512, y: 467)
    func arc(from start: CGFloat, to end: CGFloat, color: NSColor) {
        let path = NSBezierPath()
        path.appendArc(withCenter: pivot, radius: 258, startAngle: start, endAngle: end, clockwise: true)
        path.lineWidth = 100
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }
    arc(from: 216, to: -36, color: ink.withAlphaComponent(0.23))
    arc(from: 216, to: 45, color: ink)

    ink.setFill()
    let needle = NSBezierPath()
    // Tangents between the hub and the rounded tip, directed at the end of the arc.
    needle.appendArc(withCenter: pivot, radius: 74, startAngle: -25.5, endAngle: 115.5, clockwise: true)
    needle.appendArc(withCenter: NSPoint(x: 618, y: 573), radius: 24,
                     startAngle: 115.5, endAngle: -25.5, clockwise: true)
    needle.close()
    needle.fill()
}

let iconset = URL(fileURLWithPath: "build/AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let pixels = points * factor
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)!
        drawIcon(in: NSGraphicsContext.current!.cgContext, pixels: pixels)
        NSGraphicsContext.restoreGraphicsState()

        image.size = NSSize(width: points, height: points)
        let suffix = factor == 1 ? "" : "@2x"
        let name = "icon_\(points)x\(points)\(suffix).png"
        try image.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}

let pack = Process()
pack.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
pack.arguments = ["--convert", "icns", iconset.path, "--output", "App/AppIcon.icns"]
try pack.run()
pack.waitUntilExit()
exit(pack.terminationStatus)
