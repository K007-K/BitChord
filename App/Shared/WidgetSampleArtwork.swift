// Generates atmospheric studio sample artwork for idle Settings previews and debug galleries without external assets.

import UIKit

extension WidgetArt {
    /// Generates a dark, moody studio neon cover used when no live track artwork is cached yet.
    static func makeSampleArt() -> WidgetArt? {
        let size = CGSize(width: 480, height: 480)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let space = CGColorSpaceCreateDeviceRGB()

            // Deep midnight-slate base gradient.
            if let baseGradient = CGGradient(
                colorsSpace: space,
                colors: [
                    UIColor(red: 0.08, green: 0.11, blue: 0.22, alpha: 1).cgColor,
                    UIColor(red: 0.14, green: 0.06, blue: 0.14, alpha: 1).cgColor,
                    UIColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1).cgColor,
                ] as CFArray,
                locations: [0, 0.55, 1]
            ) {
                cg.drawLinearGradient(baseGradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }

            // Warm crimson spotlight glow upper-center-right.
            if let crimsonGlow = CGGradient(
                colorsSpace: space,
                colors: [
                    UIColor(red: 0.96, green: 0.18, blue: 0.30, alpha: 0.65).cgColor,
                    UIColor(red: 0.55, green: 0.08, blue: 0.22, alpha: 0.22).cgColor,
                    UIColor.clear.cgColor,
                ] as CFArray,
                locations: [0, 0.45, 1]
            ) {
                cg.drawRadialGradient(
                    crimsonGlow,
                    startCenter: CGPoint(x: 310, y: 155),
                    startRadius: 10,
                    endCenter: CGPoint(x: 310, y: 155),
                    endRadius: 260,
                    options: []
                )
            }

            // Cool electric sapphire counter-glow lower-left.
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
                    startCenter: CGPoint(x: 130, y: 310),
                    startRadius: 8,
                    endCenter: CGPoint(x: 130, y: 310),
                    endRadius: 230,
                    options: []
                )
            }

            // Subtle architectural acoustic arcs (clean geometric abstraction).
            cg.saveGState()
            cg.setStrokeColor(UIColor(white: 1, alpha: 0.10).cgColor)
            cg.setLineWidth(1.5)
            for radius in stride(from: CGFloat(72), through: CGFloat(192), by: 28) {
                let rect = CGRect(x: 240 - radius, y: 215 - radius, width: radius * 2, height: radius * 2)
                cg.strokeEllipse(in: rect)
            }
            cg.restoreGState()

            // Crisp BitChord emblem (three layered tilted soundwaves centered cleanly).
            let pathColor = UIColor(white: 1, alpha: 0.92).cgColor
            cg.saveGState()
            cg.translateBy(x: 240, y: 215)
            cg.setStrokeColor(pathColor)
            cg.setLineCap(.round)
            for (index, width) in [18.0, 16.0, 14.0].enumerated() {
                cg.setLineWidth(width)
                let yOffset = CGFloat(index - 1) * 32
                let halfSpan = CGFloat(66 - index * 8)
                let wave = UIBezierPath()
                wave.move(to: CGPoint(x: -halfSpan, y: yOffset - 8))
                wave.addQuadCurve(to: CGPoint(x: halfSpan, y: yOffset + 6), controlPoint: CGPoint(x: 0, y: yOffset + 22))
                cg.addPath(wave.cgPath)
                cg.strokePath()
            }
            cg.restoreGState()
        }
        return WidgetArt.make(from: image)
    }
}
