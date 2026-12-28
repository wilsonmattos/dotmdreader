// Background of the disk image window: this app's colors. 600 x 400 points at 1x and 2x.
//   swift Resources/dmg-background.swift <out.tiff>
import AppKit
let w = 600.0, h = 400.0
func c(_ x: Int) -> NSColor { NSColor(srgbRed: Double(x >> 16) / 255, green: Double(x >> 8 & 255) / 255, blue: Double(x & 255) / 255, alpha: 1) }
func page(_ k: Double) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * k), pixelsHigh: Int(h * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    r.size = NSSize(width: w, height: h)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSGradient(starting: c(0xF9FAFE), ending: c(0xDCE1F5))!.draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: -90)
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 258, y: 210)); arrow.line(to: NSPoint(x: 340, y: 210))
    arrow.move(to: NSPoint(x: 318, y: 232)); arrow.line(to: NSPoint(x: 340, y: 210)); arrow.line(to: NSPoint(x: 318, y: 188))
    arrow.lineWidth = 7; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round; c(0x3B46A8).setStroke(); arrow.stroke()
    let text = NSAttributedString(string: "Drag dotMD Reader onto Applications", attributes: [.font: NSFont.systemFont(ofSize: 19, weight: .semibold), .foregroundColor: c(0x1D2242)])
    text.draw(at: NSPoint(x: (w - text.size().width) / 2, y: 340))
    NSGraphicsContext.restoreGraphicsState(); return r
}
try NSBitmapImageRep.representationOfImageReps(in: [page(1), page(2)], using: .tiff, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
