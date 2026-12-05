// Photorealistic vinyl LP disc, album sleeve, turntable tonearm platter, and progress bar shared across widgets.

import SwiftUI
import WidgetKit

// MARK: - Playback Progress Bar

/// Slim capsule playback timeline shared by Glass, Vinyl, Minimal, and Lock Screen layouts.
struct WidgetProgressBar: View {
    var progress: Double
    var tint: Color = .white
    var height: CGFloat = 3

    var body: some View {
        let clamped = min(1, max(0, progress))
        GeometryReader { proxy in
            let fillWidth = max(height, proxy.size.width * clamped)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.20))
                if clamped > 0 {
                    Capsule()
                        .fill(tint)
                        .frame(width: fillWidth)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Vinyl LP Record

/// Detailed dark vinyl disc with concentric grooves, dual angular sheen, centered album cover label, and spindle hole.
struct VinylRecordDisc: View {
    var art: WidgetArt?
    var diameter: CGFloat

    var body: some View {
        let labelSize = diameter * 0.37
        let spindleSize = max(5, diameter * 0.055)
        ZStack {
            // Outer dark vinyl mass with radial tone depth.
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.14, green: 0.14, blue: 0.16),
                            Color(red: 0.07, green: 0.07, blue: 0.09),
                            Color(red: 0.03, green: 0.03, blue: 0.04),
                        ],
                        center: .center,
                        startRadius: labelSize * 0.45,
                        endRadius: diameter * 0.5
                    )
                )

            // Concentric vinyl micro-grooves drawn cleanly in one raster pass.
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let maxRadius = min(size.width, size.height) * 0.49
                let minRadius = (labelSize * 0.54)
                let count = 18
                for index in 0..<count {
                    let fraction = CGFloat(index) / CGFloat(max(count - 1, 1))
                    let radius = minRadius + (maxRadius - minRadius) * fraction
                    let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    let alpha = index.isMultiple(of: 3) ? 0.11 : 0.055
                    context.stroke(
                        Path(ellipseIn: rect),
                        with: .color(.white.opacity(alpha)),
                        lineWidth: 0.6
                    )
                }
            }

            // Signature diagonal vinyl gloss reflection.
            Circle()
                .fill(
                    AngularGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .white.opacity(0.18), location: 0.10),
                            .init(color: .clear, location: 0.24),
                            .init(color: .clear, location: 0.48),
                            .init(color: .white.opacity(0.15), location: 0.60),
                            .init(color: .clear, location: 0.74),
                            .init(color: .clear, location: 1.0),
                        ],
                        center: .center
                    )
                )

            // Crisp outer edge bevel.
            Circle()
                .strokeBorder(.white.opacity(0.16), lineWidth: 0.8)

            // Center printed album label.
            Group {
                if let art {
                    Image(uiImage: art.cover)
                        .resizable()
                        .widgetAccentedArt()
                        .scaledToFill()
                } else {
                    WidgetPlaceholderArt()
                }
            }
            .frame(width: labelSize, height: labelSize)
            .clipShape(Circle())
            .overlay {
                Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.8)
            }

            // Brushed center spindle collar & hole.
            Circle()
                .fill(Color(white: 0.10))
                .frame(width: spindleSize + 3, height: spindleSize + 3)
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.32), lineWidth: 0.8)
                }
        }
        .frame(width: diameter, height: diameter)
    }
}

// MARK: - Album Sleeve + Peeking Vinyl

/// Tactile square album sleeve casting a soft drop shadow over a vinyl LP peeking out the right edge.
struct VinylSleeveAndDiscView: View {
    var art: WidgetArt?
    var sleeveSize: CGFloat

    var body: some View {
        let discSize = sleeveSize * 0.90
        let peekOffset = sleeveSize * 0.36
        let corner = max(6, sleeveSize * 0.085)

        ZStack(alignment: .leading) {
            VinylRecordDisc(art: art, diameter: discSize)
                .offset(x: peekOffset)

            Group {
                if let art {
                    Image(uiImage: art.cover)
                        .resizable()
                        .widgetAccentedArt()
                        .scaledToFill()
                } else {
                    WidgetPlaceholderArt()
                }
            }
            .frame(width: sleeveSize, height: sleeveSize)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.65), radius: 5, x: 3, y: 1)
        }
        .frame(width: peekOffset + discSize, height: sleeveSize, alignment: .leading)
        .accessibilityLabel(SharedStrings.widgetArtwork)
    }
}

// MARK: - Metallic Turntable Tonearm

/// Precision brushed-aluminum curved tonearm with pivot well and angled cartridge resting on the outer LP grooves.
struct VinylTonearmView: View {
    var diameter: CGFloat

    var body: some View {
        let pivotSize = max(18, diameter * 0.14)
        ZStack(alignment: .topTrailing) {
            // Tonearm shaft + cartridge headshell drawn in one normalized path.
            Canvas { context, size in
                let pivot = CGPoint(x: size.width * 0.84, y: size.height * 0.14)
                let elbow = CGPoint(x: size.width * 0.82, y: size.height * 0.48)
                let tip = CGPoint(x: size.width * 0.67, y: size.height * 0.72)

                var arm = Path()
                arm.move(to: pivot)
                arm.addLine(to: elbow)
                arm.addQuadCurve(to: tip, control: CGPoint(x: size.width * 0.79, y: size.height * 0.60))

                // Soft shadow under the metallic tube.
                context.stroke(
                    arm.applying(CGAffineTransform(translationX: -2, y: 3)),
                    with: .color(.black.opacity(0.55)),
                    style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
                )
                // Brushed aluminum arm tube.
                context.stroke(
                    arm,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(white: 0.86),
                            Color(white: 0.62),
                            Color(white: 0.82),
                        ]),
                        startPoint: pivot,
                        endPoint: tip
                    ),
                    style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
                )

                // Angled cartridge headshell.
                let headCenter = tip
                var transform = CGAffineTransform(translationX: headCenter.x, y: headCenter.y)
                transform = transform.rotated(by: .pi * 0.24)
                let cartridge = RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .path(in: CGRect(x: -5, y: -9, width: 10, height: 18))
                    .applying(transform)
                context.fill(cartridge, with: .color(Color(white: 0.26)))
                context.stroke(cartridge, with: .color(.white.opacity(0.32)), lineWidth: 0.7)
            }

            // Top-right turntable gimbal pivot well & metal cap.
            ZStack {
                Circle()
                    .fill(Color(white: 0.08))
                    .frame(width: pivotSize + 8, height: pivotSize + 8)
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.8)
                    }
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(white: 0.82), Color(white: 0.42)],
                            center: .topLeading,
                            startRadius: 1,
                            endRadius: pivotSize * 0.6
                        )
                    )
                    .frame(width: pivotSize, height: pivotSize)
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
            }
            .offset(x: -diameter * 0.04, y: diameter * 0.02)
        }
        .frame(width: diameter * 1.12, height: diameter)
        .allowsHitTesting(false)
    }
}

/// Complete turntable platter deck combining recessed rim, VinylRecordDisc, and tonearm.
struct VinylTurntableDeckView: View {
    var art: WidgetArt?
    var diameter: CGFloat

    var body: some View {
        ZStack {
            // Subtle recessed platter bay.
            Circle()
                .fill(Color.black.opacity(0.38))
                .frame(width: diameter + 10, height: diameter + 10)
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.08), lineWidth: 1)
                }

            VinylRecordDisc(art: art, diameter: diameter)
                .shadow(color: .black.opacity(0.55), radius: 8, y: 4)

            VinylTonearmView(diameter: diameter)
        }
        .frame(width: diameter * 1.15, height: diameter + 10)
        .accessibilityLabel(SharedStrings.widgetArtwork)
    }
}

/// Warm matte slate surface used behind Vinyl widget variants.
struct VinylPlatterBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0x1E / 255, green: 0x21 / 255, blue: 0x29 / 255),
                Color(red: 0x13 / 255, green: 0x14 / 255, blue: 0x19 / 255),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .accessibilityHidden(true)
    }
}

/// Warm dark cardboard/vinyl card used behind Vinyl sleeve widgets.
struct VinylSleeveBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0x20 / 255, green: 0x19 / 255, blue: 0x1C / 255),
                Color(red: 0x13 / 255, green: 0x10 / 255, blue: 0x13 / 255),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .accessibilityHidden(true)
    }
}
