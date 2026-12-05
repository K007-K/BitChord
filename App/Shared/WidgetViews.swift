// Home-screen widget entry views (Compact 2×2, Wide 4×2, Pill 4×1), shared backdrops, and tactile transport controls.

import AppIntents
import SwiftUI
import WidgetKit

// Ports res/layout/widget_media_compact.xml, widget_media_wide.xml and widget_media_pill.xml.
//
// Compiled into the app as well as the widget so the app's tests and Widgets screen can lay
// them out; the widget draws them through WidgetKit's container background, the app inline.

/// Where a widget view is being drawn.
enum WidgetCanvas {
    /// On the Home Screen / Lock Screen: the background goes to WidgetKit (`containerBackground`).
    case widgetKit
    /// Inside the app (tests, Settings preview, debug gallery): drawn inline and clipped like a widget.
    case inline
}

/// Shared BitChord crimson accent color matching the app tint.
enum WidgetPalette {
    static let crimson = Color(red: 0.98, green: 0.16, blue: 0.27)
    static let minimalSurface = Color(red: 0x0B / 255, green: 0x0C / 255, blue: 0x10 / 255)
}

/// The Android widget's stand-in cover (`widget_preview_art.xml`): used when a track has no art and
/// in idle states. The bottom third darkens on its own, standing in for the scrim.
struct WidgetPlaceholderArt: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: Color(red: 0x2E / 255, green: 0x34 / 255, blue: 0x46 / 255), location: 0),
                .init(color: Color(red: 0x1B / 255, green: 0x21 / 255, blue: 0x30 / 255), location: 0.45),
                .init(color: Color(red: 0x07 / 255, green: 0x09 / 255, blue: 0x0E / 255), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// Full-bleed cover whose foot dissolves into a blur for the transport band (MediaWidgetArt.render):
/// the blurred copy ramps in over a region taller than the band and stops short of full, then a
/// scrim darkens the band itself.
struct WidgetCoverBackdrop: View {
    var art: WidgetArt?
    /// Height of the transport band in points (`widget_band_compact` 66 / `widget_band_wide` 64).
    var band: CGFloat

    /// MediaWidgetArt.BLUR_REGION_SCALE: how much taller than the band the blur's ramp is.
    static let blurRegionScale: CGFloat = 2.2

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 1)
            let region = min(band * Self.blurRegionScale, height)
            let rampStart = (height - region) / height
            let bandStart = (height - band) / height
            ZStack {
                if let art {
                    Image(uiImage: art.cover)
                        .resizable()
                        .widgetAccentedArt()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                    Image(uiImage: art.softened)
                        .resizable()
                        .widgetAccentedArt()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .clear, location: rampStart),
                                    .init(color: .black.opacity(0.35), location: rampStart + (bandStart - rampStart) * 0.6),
                                    .init(color: .black.opacity(0.94), location: bandStart),
                                    .init(color: .black.opacity(0.94), location: 1),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: max(0, bandStart - 0.16)),
                            .init(color: .black.opacity(0.66), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                } else {
                    WidgetPlaceholderArt()
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Rich blurred, darkened album-colour backdrop specifically for the 4×1 pill widget's Artwork style.
struct WidgetPillBackdrop: View {
    var art: WidgetArt?

    var body: some View {
        ZStack {
            if let art {
                Image(uiImage: art.body)
                    .resizable()
                    .widgetAccentedArt()
                    .scaledToFill()
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.24),
                        Color.black.opacity(0.42),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                WidgetPlaceholderArt()
            }
        }
        .accessibilityHidden(true)
    }
}

/// Tactile transport glyph button with optional foreground tint and slim active highlight pill.
struct WidgetControl<Intent: AppIntent>: View {
    var intent: Intent
    var symbol: String
    var label: String
    var opacity: Double
    var isLive: Bool
    var glyph: CGFloat
    var height: CGFloat
    var fillsWidth = true
    var tint: Color = .white
    var pillHighlight = false

    var body: some View {
        let icon = Image(systemName: symbol)
            .font(.system(size: glyph, weight: .semibold))
            .foregroundStyle(tint)
            .opacity(opacity)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .frame(width: fillsWidth ? nil : max(28, height * 0.85), height: height)
            .background {
                if pillHighlight {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.white.opacity(0.18))
                        .frame(width: 28, height: 24)
                }
            }
            .contentShape(Rectangle())
        if isLive {
            Button(intent: intent) { icon }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
        } else {
            icon.accessibilityLabel(label)
        }
    }
}

/// Focal play/pause button variants (frosted glass disc, solid white hero disc, or dark OLED capsule).
enum WidgetPlayButtonAppearance {
    case frostedCircle(size: CGFloat)
    case solidWhiteCircle(size: CGFloat)
    case minimalCapsule(width: CGFloat, height: CGFloat)
}

struct WidgetPlayControl: View {
    var face: WidgetFace
    var appearance: WidgetPlayButtonAppearance
    var glyphSize: CGFloat

    var body: some View {
        let buttonFace = Group {
            switch appearance {
            case .frostedCircle(let size):
                Image(systemName: face.toggleSymbol)
                    .font(.system(size: glyphSize, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(.white.opacity(0.18), in: Circle())
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.16), lineWidth: 0.8)
                    }
            case .solidWhiteCircle(let size):
                Image(systemName: face.toggleSymbol)
                    .font(.system(size: glyphSize, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.90))
                    .frame(width: size, height: size)
                    .background(.white.opacity(face.hasTrack ? 0.96 : 0.40), in: Circle())
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            case .minimalCapsule(let width, let height):
                Image(systemName: face.toggleSymbol)
                    .font(.system(size: glyphSize, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: width, height: height)
                    .background(.white.opacity(0.14), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.8)
                    }
            }
        }
        .opacity(face.opacity(.togglePlayPause))

        if face.hasTrack {
            Button(intent: TogglePlaybackIntent()) { buttonFace }
                .buttonStyle(.plain)
                .accessibilityLabel(face.toggleLabel)
        } else {
            buttonFace.accessibilityLabel(face.toggleLabel)
        }
    }
}

extension View {
    @ViewBuilder
    func widgetBackground<Background: View>(
        _ canvas: WidgetCanvas,
        borderOpacity: Double = 0,
        @ViewBuilder _ background: () -> Background
    ) -> some View {
        switch canvas {
        case .widgetKit:
            containerBackground(for: .widget) { background() }
        case .inline:
            self.background { background() }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay {
                    if borderOpacity > 0 {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(.white.opacity(borderOpacity), lineWidth: 1)
                    }
                }
        }
    }
}

extension Image {
    /// Ensures iOS 18+ Tinted/Accented Home Screen mode renders album covers cleanly instead of solid tint slabs.
    @ViewBuilder
    func widgetAccentedArt() -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *) {
            self.widgetAccentedRenderingMode(.desaturated)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// The 2×2 (`systemSmall`) widget supporting `.artwork`, `.glass`, `.vinyl`, and `.minimal`.
struct CompactWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var style: WidgetStyle = .artwork
    var canvas: WidgetCanvas = .widgetKit

    static let band: CGFloat = 72

    var body: some View {
        let face = WidgetFace(snapshot)
        StyledCompactContent(face: face, art: art, style: style)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .styleBackground(style, art: art, band: Self.band, canvas: canvas)
            .widgetURL(SharedConstants.openPlayerURL)
    }
}

/// The 4×2 (`systemMedium`) wide widget supporting `.artwork`, `.glass`, `.vinyl`, and `.minimal`.
struct WideWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var style: WidgetStyle = .artwork
    var canvas: WidgetCanvas = .widgetKit

    static let band: CGFloat = 64

    var body: some View {
        let face = WidgetFace(snapshot)
        StyledWideContent(face: face, art: art, style: style)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .styleBackground(style, art: art, band: Self.band, canvas: canvas)
            .widgetURL(SharedConstants.openPlayerURL)
    }
}

/// The 4×1 horizontal music bar pill placed in the `.systemMedium` slot supporting `.artwork`, `.glass`, `.vinyl`, and `.minimal`.
struct PillWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var style: WidgetStyle = .artwork
    var canvas: WidgetCanvas = .widgetKit

    var body: some View {
        let face = WidgetFace(snapshot)
        StyledPillContent(face: face, art: art, style: style)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .pillBackground(style, art: art, canvas: canvas)
            .widgetURL(SharedConstants.openPlayerURL)
    }
}
