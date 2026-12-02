// Renders App/Houki/Assets.xcassets/AppIcon.appiconset.
// Usage: App/Tools/make-app-icon.sh (combines this file with Houki/BroomShape.swift).
import AppKit

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a).cgColor
}

func render(size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let space = CGColorSpaceCreateDeviceRGB()

    // Rounded-square tile with the standard macOS icon margins.
    let tile = CGRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
    let radius = tile.width * 0.225
    let tilePath = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.010), blur: s * 0.028, color: color(0, 0, 0, 0.25))
    ctx.addPath(tilePath)
    ctx.setFillColor(color(0.90, 0.94, 0.99))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let background = CGGradient(colorsSpace: space, colors: [color(1, 1, 1), color(0.90, 0.94, 0.99)] as CFArray,
                                locations: [0, 1])!
    ctx.drawLinearGradient(background, start: CGPoint(x: tile.midX, y: tile.maxY),
                           end: CGPoint(x: tile.midX, y: tile.minY), options: [])

    // The broom's visual weight sits low and right, so nudge it toward the centre.
    let broomRect = tile.insetBy(dx: tile.width * 0.09, dy: tile.height * 0.09)
        .offsetBy(dx: -s * 0.055, dy: s * 0.035)
    let t = BroomShape.transform(in: broomRect)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: s * 0.006, height: -s * 0.014), blur: s * 0.03,
                  color: color(0.25, 0.35, 0.55, 0.22))
    ctx.addPath(BroomShape.handle(t))
    ctx.setFillColor(color(0.74, 0.52, 0.31))
    ctx.fillPath()
    ctx.addPath(BroomShape.bristles(t))
    ctx.setFillColor(color(0.98, 0.80, 0.42))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(BroomShape.bristles(t))
    ctx.clip()
    let highlight = CGGradient(colorsSpace: space, colors: [color(1, 1, 1, 0.28), color(1, 1, 1, 0)] as CFArray,
                               locations: [0, 1])!
    ctx.drawLinearGradient(highlight, start: CGPoint(x: tile.minX, y: tile.maxY),
                           end: CGPoint(x: tile.midX, y: tile.midY), options: [.drawsAfterEndLocation])
    ctx.addPath(BroomShape.bristleLines(t))
    ctx.setStrokeColor(color(0.85, 0.62, 0.28))
    ctx.setLineWidth(s * 0.007)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.addPath(BroomShape.binding(t))
    ctx.setFillColor(color(0.90, 0.33, 0.28))
    ctx.fillPath()
    ctx.restoreGState()

    // Hairline edge so the light tile stays visible on light backgrounds.
    let edgeInset = max(s / 512, 0.5)
    ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: edgeInset, dy: edgeInset), cornerWidth: radius - edgeInset,
                       cornerHeight: radius - edgeInset, transform: nil))
    ctx.setStrokeColor(color(0, 0, 0, 0.06))
    ctx.setLineWidth(edgeInset * 2)
    ctx.strokePath()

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
