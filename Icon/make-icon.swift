// The power symbol turned on its side until its stroke becomes the tail of a Q.
// swift Icon/make-icon.swift   → Icon/Q.icns
import AppKit

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: rep)!, c = g.cgContext
    let k = CGFloat(px) / 1024
    c.scaleBy(x: k, y: k)
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.addPath(tile); c.clip()
    let grad = CGGradient(colorsSpace: nil, colors: [CGColor(red: 0.17, green: 0.18, blue: 0.21, alpha: 1), CGColor(red: 0.03, green: 0.03, blue: 0.04, alpha: 1)] as CFArray, locations: nil)!
    c.drawLinearGradient(grad, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    c.translateBy(x: 500, y: 524)
    c.rotate(by: -135 * .pi / 180)              // clockwise: the stroke goes from the top to the lower right
    c.setLineCap(.round); c.setLineWidth(72)
    c.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    let gap = 33 * CGFloat.pi / 180
    c.addArc(center: .zero, radius: 232, startAngle: .pi / 2 + gap, endAngle: .pi / 2 - gap, clockwise: false)
    c.strokePath()
    c.setStrokeColor(CGColor(red: 0.29, green: 0.58, blue: 0.95, alpha: 1))
    c.move(to: CGPoint(x: 0, y: 70)); c.addLine(to: CGPoint(x: 0, y: 318)); c.strokePath()
    return rep.representation(using: .png, properties: [:])!
}
let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("Q-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try draw(s).write(to: set.appendingPathComponent("icon_\(s)x\(s).png"))
    try draw(s * 2).write(to: set.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", dir.appendingPathComponent("Q.icns").path]
try p.run(); p.waitUntilExit()
try FileManager.default.removeItem(at: set)
