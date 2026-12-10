// Generates atmospheric studio sample artwork for idle Settings previews and debug galleries without external assets.

import UIKit

extension WidgetArt {
    /// Cached studio sample artwork so concurrent Widget Gallery calls share a single bitmap set.
    static let sharedSampleArt: WidgetArt? = makeSampleArt()

    /// Generates a dark, moody studio cover used when no live track artwork is cached yet.
    static func makeSampleArt() -> WidgetArt? {
        let size = CGSize(width: 480, height: 480)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let space = CGColorSpaceCreateDeviceRGB()

            // Deep midnight-slate base gradient.
            if let baseGradient = CGGradient(
                colorsSpace: space,
                colors: [
                    UIColor(red: 0.08, green: 0.11, blue: 0.22, alpha: 1).cgColor,
                    UIColor(red: 0.15, green: 0.07, blue: 0.16, alpha: 1).cgColor,
                    UIColor(red: 0.03, green: 0.04, blue: 0.09, alpha: 1).cgColor,
                ] as CFArray,
                locations: [0, 0.55, 1]
            ) {
                cg.drawLinearGradient(baseGradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }

            // Warm crimson spotlight glow upper-right.
            if let crimsonGlow = CGGradient(
                colorsSpace: space,
                colors: [
                    UIColor(red: 0.94, green: 0.18, blue: 0.32, alpha: 0.62).cgColor,
                    UIColor(red: 0.52, green: 0.08, blue: 0.24, alpha: 0.22).cgColor,
                    UIColor.clear.cgColor,
                ] as CFArray,
                locations: [0, 0.45, 1]
            ) {
                cg.drawRadialGradient(
                    crimsonGlow,
                    startCenter: CGPoint(x: 325, y: 150),
                    startRadius: 10,
                    endCenter: CGPoint(x: 325, y: 150),
                    endRadius: 270,
                    options: []
                )
            }

            // Cool sapphire counter-glow lower-left.
            if let blueGlow = CGGradient(
                colorsSpace: space,
                colors: [
                    UIColor(red: 0.16, green: 0.52, blue: 0.96, alpha: 0.52).cgColor,
                    UIColor.clear.cgColor,
                ] as CFArray,
                locations: [0, 1]
            ) {
                cg.drawRadialGradient(
                    blueGlow,
                    startCenter: CGPoint(x: 125, y: 315),
                    startRadius: 8,
                    endCenter: CGPoint(x: 125, y: 315),
                    endRadius: 235,
                    options: []
                )
            }

            // Subtle translucent vinyl-inspired arcs (no foreground glyph collision with widget text or buttons).
            cg.saveGState()
            cg.setStrokeColor(UIColor(white: 1, alpha: 0.075).cgColor)
            cg.setLineWidth(1.2)
            for radius in stride(from: CGFloat(64), through: CGFloat(210), by: 28) {
                let rect = CGRect(x: 240 - radius, y: 215 - radius, width: radius * 2, height: radius * 2)
                cg.strokeEllipse(in: rect)
            }
            cg.restoreGState()
        }
        return WidgetArt.make(from: image)
    }
}
