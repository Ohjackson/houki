// Renders App/Houki/Assets.xcassets/AppIcon.appiconset.
// Usage: App/Tools/make-app-icon.sh (combines this file with Houki/BroomShape.swift).
import AppKit

func render(size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Rounded-square tile with the standard macOS icon margins.
    let tile = CGRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
    let radius = tile.width * 0.225
    let tilePath = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(tilePath)
    ctx.setFillColor(NSColor(srgbRed: 0.10, green: 0.18, blue: 0.31, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        NSColor(srgbRed: 0.20, green: 0.36, blue: 0.58, alpha: 1).cgColor,
        NSColor(srgbRed: 0.09, green: 0.16, blue: 0.30, alpha: 1).cgColor,
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: tile.midX, y: tile.maxY),
                           end: CGPoint(x: tile.midX, y: tile.minY), options: [])

    // Swept dust: a few soft dots at the lower left.
    for (x, y, r, a) in [(0.24, 0.22, 0.020, 0.55), (0.31, 0.17, 0.013, 0.45), (0.20, 0.30, 0.010, 0.35),
                         (0.36, 0.24, 0.008, 0.35), (0.27, 0.12, 0.007, 0.30)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        ctx.setFillColor(NSColor(white: 1, alpha: a).cgColor)
        ctx.fillEllipse(in: CGRect(x: s * x - s * r, y: s * y - s * r, width: s * r * 2, height: s * r * 2))
    }

    let broomRect = tile.insetBy(dx: tile.width * 0.10, dy: tile.height * 0.10)
    let t = BroomShape.transform(in: broomRect)
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.02,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(BroomShape.handle(t))
    ctx.setFillColor(NSColor(srgbRed: 0.72, green: 0.50, blue: 0.29, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.addPath(BroomShape.bristles(t))
    ctx.setFillColor(NSColor(srgbRed: 0.93, green: 0.78, blue: 0.47, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.addPath(BroomShape.bristleLines(t))
    ctx.setStrokeColor(NSColor(srgbRed: 0.76, green: 0.58, blue: 0.30, alpha: 1).cgColor)
    ctx.setLineWidth(s * 0.007)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.addPath(BroomShape.binding(t))
    ctx.setFillColor(NSColor(srgbRed: 0.80, green: 0.30, blue: 0.24, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Houki/Assets.xcassets/AppIcon.appiconset"
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try render(size: pixels).write(to: URL(fileURLWithPath: "\(output)/\(name)"))
        images.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)"])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: URL(fileURLWithPath: "\(output)/Contents.json"))
print("Wrote \(images.count) icons to \(output)")
