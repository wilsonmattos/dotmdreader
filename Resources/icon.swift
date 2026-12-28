// swift Resources/icon.swift <folder>: draws the icon, ".md" with an amber dot, and writes dotMDreader.icns
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1]), set = out.appendingPathComponent("dotMDreader.iconset")
try? FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
func c(_ h: Int) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
func draw(_ px: Int) -> Data {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); let g = NSGraphicsContext.current!.cgContext
    g.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let box = NSRect(x: 100, y: 100, width: 824, height: 824), shape = NSBezierPath(roundedRect: box, xRadius: 186, yRadius: 186)
    g.saveGState(); let u = CGFloat(px) / 1024; g.setShadow(offset: CGSize(width: 0, height: -10 * u), blur: 28 * u, /* shadows ignore the scale of the drawing */ color: NSColor.black.withAlphaComponent(0.3).cgColor); c(0x1B1F38).setFill(); shape.fill(); g.restoreGState()
    g.saveGState(); shape.addClip()
    NSGradient(starting: c(0x2B315A), ending: c(0x171A31))!.draw(in: box, angle: -90)
    let small = px <= 32
    let font = NSFont(name: small ? "Seravek-Medium" : "Seravek-Light", size: small ? 470 : 404)!, s = NSAttributedString(string: "md", attributes: [.font: font, .foregroundColor: c(0xF5F6FB), .kern: -14])
    let w = s.size().width, dot: CGFloat = small ? 110 : 82, gap: CGFloat = 30, x = 512 - (w + dot + gap - 14) / 2, base: CGFloat = small ? 372 : 412
    c(0xF2BE68).setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: base - 4, width: dot, height: dot)).fill()
    s.draw(at: NSPoint(x: x + dot + gap, y: base + font.descender))
    g.restoreGState(); NSGraphicsContext.restoreGraphicsState(); return r.representation(using: .png, properties: [:])!
}
for (n, p) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] { try draw(p).write(to: set.appendingPathComponent("icon_\(n).png")) }
