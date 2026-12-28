// Draws the app icon and writes it as an .icns file: swift app/icon.swift build/icon.icns
// Three stars joined by lines, as on a star map. The brightest one is the open page.
import AppKit

/// The icon on Apple's grid: a rounded square of 824 points in the middle of 1024.
func draw(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let small = size <= 32
    func colour(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a) }
    func shade(_ from: CGColor, _ to: CGColor) -> CGGradient { CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [from, to] as CFArray, locations: [0, 1])! }

    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * CGFloat(size) / 1024), blur: 24 * CGFloat(size) / 1024, color: colour(0, 0, 0, 0.35))
    c.addPath(tile); c.setFillColor(colour(20, 28, 60)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(tile); c.clip()
    c.drawLinearGradient(shade(colour(46, 74, 140), colour(13, 18, 42)), start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    let bright = CGPoint(x: 372, y: 632), right = CGPoint(x: 706, y: 560), low = CGPoint(x: 470, y: 330)
    c.setStrokeColor(colour(190, 210, 255, small ? 0.75 : 0.5))
    c.setLineWidth(small ? 34 : 14)
    c.move(to: bright); c.addLine(to: right); c.addLine(to: low); c.addLine(to: bright)
    c.strokePath()
    if !small {
        // Far stars, few and quiet.
        for (x, y, r, a) in [(225.0, 420.0, 6.0, 0.5), (800, 760, 7, 0.55), (610, 780, 5, 0.4), (780, 300, 6, 0.45), (250, 800, 5, 0.4), (620, 210, 5, 0.35)] {
            c.setFillColor(colour(255, 255, 255, a)); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        c.drawRadialGradient(shade(colour(150, 190, 255, 0.55), colour(150, 190, 255, 0)), startCenter: bright, startRadius: 0, endCenter: bright, endRadius: 190, options: [])
    }
    func star(_ p: CGPoint, _ r: CGFloat, _ fill: CGColor) { c.setFillColor(fill); c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
    star(bright, small ? 104 : 74, colour(255, 255, 255))
    star(right, small ? 68 : 44, colour(196, 214, 255))
    star(low, small ? 68 : 44, colour(196, 214, 255))
    c.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let set = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] { try draw(points * scale).write(to: set.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png")) }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", out.path]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
