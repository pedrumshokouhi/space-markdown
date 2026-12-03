// Draws the app icon: a page with a Markdown heading mark under a magnifying lens.
// Usage: swift scripts/make_icon.swift
import AppKit

let folder = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(35, 52, 92), ending: color(18, 24, 44))!.draw(in: tile, angle: -90)

    let shadow = NSShadow()
    shadow.shadowColor = color(0, 0, 0, 0.35)
    shadow.shadowBlurRadius = 30
    shadow.shadowOffset = NSSize(width: 0, height: -14)

    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    color(250, 249, 245).setFill()
    NSBezierPath(roundedRect: NSRect(x: 262, y: 224, width: 440, height: 576), xRadius: 40, yRadius: 40).fill()
    NSGraphicsContext.restoreGraphicsState()

    // The "#" of a Markdown heading, then lines of text.
    let ink = color(30, 42, 74)
    ink.setStroke()
    let hash = NSBezierPath()
    hash.lineWidth = 30
    hash.lineCapStyle = .round
    for (a, b) in [((356, 590), (386, 724)), ((428, 590), (458, 724)), ((332, 632), (468, 632)), ((346, 686), (482, 686))] {
        hash.move(to: NSPoint(x: a.0, y: a.1))
        hash.line(to: NSPoint(x: b.0, y: b.1))
    }
    hash.stroke()
    color(190, 192, 200).setFill()
    for (y, w) in [(508, 316), (440, 270), (372, 316), (304, 190)] {
        NSBezierPath(roundedRect: NSRect(x: 326, y: y, width: w, height: 26), xRadius: 13, yRadius: 13).fill()
    }

    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    let handle = NSBezierPath()
    handle.lineWidth = 62
    handle.lineCapStyle = .round
    handle.move(to: NSPoint(x: 714, y: 292))
    handle.line(to: NSPoint(x: 812, y: 194))
    color(255, 176, 59).setStroke()
    handle.stroke()
    let ring = NSBezierPath(ovalIn: NSRect(x: 510, y: 258, width: 236, height: 236))
    color(255, 255, 255, 0.28).setFill()
    ring.fill()
    ring.lineWidth = 42
    ring.stroke()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = "icon_\(size)@\(factor)x.png"
        try draw(size * factor).write(to: folder.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(factor)x", "filename": name])
    }
}
let info = ["version": 1, "author": "xcode"] as [String: Any]
try JSONSerialization.data(withJSONObject: ["images": images, "info": info], options: .prettyPrinted)
    .write(to: folder.appendingPathComponent("Contents.json"))
try JSONSerialization.data(withJSONObject: ["info": info])
    .write(to: folder.deletingLastPathComponent().appendingPathComponent("Contents.json"))
print("icon written")
