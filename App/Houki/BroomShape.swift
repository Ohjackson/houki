import CoreGraphics

/// The broom drawn by the app icon and the menu bar icon.
/// Coordinates are in a unit square (y up); `transform` maps it into the target rect.
enum BroomShape {
    /// Tilt of the broom, in radians (counter-clockwise from upright).
    static let tilt: CGFloat = 0.62

    static func transform(in rect: CGRect) -> CGAffineTransform {
        CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width, y: rect.height)
            .translatedBy(x: 0.5, y: 0.5)
            .rotated(by: tilt)
            .scaledBy(x: 0.86, y: 0.86)
            .translatedBy(x: -0.5, y: -0.5)
    }

    static func handle(_ t: CGAffineTransform) -> CGPath {
        let path = CGMutablePath()
        path.addRoundedRect(in: CGRect(x: 0.455, y: 0.5, width: 0.09, height: 0.54),
                            cornerWidth: 0.045, cornerHeight: 0.045, transform: t)
        return path
    }

    static func binding(_ t: CGAffineTransform) -> CGPath {
        let path = CGMutablePath()
        path.addRoundedRect(in: CGRect(x: 0.385, y: 0.44, width: 0.23, height: 0.09),
                            cornerWidth: 0.025, cornerHeight: 0.025, transform: t)
        return path
    }

    static func bristles(_ t: CGAffineTransform) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0.39, y: 0.45), transform: t)
        path.addLine(to: CGPoint(x: 0.61, y: 0.45), transform: t)
        path.addCurve(to: CGPoint(x: 0.80, y: -0.02),
                      control1: CGPoint(x: 0.70, y: 0.30), control2: CGPoint(x: 0.78, y: 0.12), transform: t)
        path.addQuadCurve(to: CGPoint(x: 0.20, y: -0.02), control: CGPoint(x: 0.5, y: 0.06), transform: t)
        path.addCurve(to: CGPoint(x: 0.39, y: 0.45),
                      control1: CGPoint(x: 0.22, y: 0.12), control2: CGPoint(x: 0.30, y: 0.30), transform: t)
        path.closeSubpath()
        return path
    }

    /// Thin lines that separate the bristles.
    static func bristleLines(_ t: CGAffineTransform) -> CGPath {
        let path = CGMutablePath()
        for x in stride(from: 0.30 as CGFloat, through: 0.70, by: 0.10) {
            let top = CGPoint(x: 0.5 + (x - 0.5) * 0.45, y: 0.40)
            let bottom = CGPoint(x: x, y: 0.06)
            path.move(to: top, transform: t)
            path.addLine(to: bottom, transform: t)
        }
        return path
    }
}
