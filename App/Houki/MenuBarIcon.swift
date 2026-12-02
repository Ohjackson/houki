import AppKit

enum IconState: Equatable {
    case idle
    case hasWork
    case critical
}

enum MenuBarIcon {
    /// Draws the broom (SF Symbols has no broom) with a dot when there is something to clean.
    static func image(for state: IconState) -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let color: NSColor = state == .critical ? .systemRed : .black
            let t = BroomShape.transform(in: CGRect(x: 0, y: 0, width: 18, height: 18))

            context.setFillColor(color.cgColor)
            for path in [BroomShape.handle(t), BroomShape.binding(t), BroomShape.bristles(t)] {
                context.addPath(path)
            }
            context.fillPath()

            // Cut thin gaps between the bristles so the shape reads as a broom at small sizes.
            context.setBlendMode(.clear)
            context.setLineWidth(0.9)
            context.setLineCap(.round)
            context.addPath(BroomShape.bristleLines(t))
            context.strokePath()
            context.setBlendMode(.normal)

            if state != .idle {
                let dot = CGRect(x: rect.maxX - 6, y: rect.maxY - 6.5, width: 5.5, height: 5.5)
                context.setFillColor(color.cgColor)
                context.fillEllipse(in: dot)
            }
            return true
        }
        image.accessibilityDescription = "Houki"
        // Template images follow the menu bar's light/dark appearance; the critical state stays red.
        image.isTemplate = state != .critical
        return image
    }
}
