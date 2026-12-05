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

/// Optional live SwiftUI callbacks used when rendering the interactive 4×1 Music Bar inside BitChord.
struct PillWidgetInteraction {
    var onTogglePlayPause: () -> Void
    var onPrevious: () -> Void
    var onNext: () -> Void
    var onToggleLike: () -> Void
    var onToggleShuffle: () -> Void
    var onSeek: (Double) -> Void
    var onOpenOutput: () -> Void
}

/// Full-bleed crisp cover anchored with subject-safe alignment and a clean bottom scrim for transport controls.
struct WidgetCoverBackdrop: View {
    var art: WidgetArt?
    /// Height of the transport band in points (`widget_band_compact` 72 / `widget_band_wide` 64).
    var band: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 1)
            let bandStart = max(0, (height - band) / height)
            ZStack(alignment: .top) {
                if let art {
                    let layout = coverLayout(for: art.cover, in: proxy.size)
                    Image(uiImage: art.cover)
                        .resizable()
                        .widgetAccentedArt()
                        .frame(width: layout.width, height: layout.height)
                        .offset(y: layout.yOffset)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                        .clipped()

                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: max(0, bandStart - 0.08)),
                            .init(color: .black.opacity(0.42), location: min(1, bandStart + 0.08)),
                            .init(color: .black.opacity(0.76), location: 1),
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

    /// Computes aspect-fill dimensions and upper-subject focal crop for wide 4×2 posters so portraits aren't decapitated.
    private func coverLayout(for image: UIImage, in container: CGSize) -> (width: CGFloat, height: CGFloat, yOffset: CGFloat) {
        let cw = max(container.width, 1)
        let ch = max(container.height, 1)
        let iw = max(image.size.width * image.scale, 1)
        let ih = max(image.size.height * image.scale, 1)
        let imageAspect = iw / ih
        let containerAspect = cw / ch
        if containerAspect > imageAspect {
            let scaledHeight = cw / imageAspect
            let overflowY = max(0, scaledHeight - ch)
            let focalY: CGFloat = containerAspect > 1.35 ? 0.10 : 0.25
            return (cw, scaledHeight, -overflowY * focalY)
        } else {
            let scaledWidth = ch * imageAspect
            return (scaledWidth, ch, 0)
        }
    }
}

/// Reusable 3-layer Dynamic Album Artwork Background: blurred enlarged cover (Layer 1) + luminance-adaptive
/// color & darkness gradient (Layer 2) with optional layered 650ms crossfade between tracks.
struct DynamicArtworkBackground: View {
    var art: WidgetArt?
    var trackKey: String = ""
    var animateTransitions: Bool = false

    @State private var activeArt: WidgetArt?
    @State private var activeKey: String = ""
    @State private var previousArt: WidgetArt?
    @State private var previousKey: String = ""
    @State private var foregroundOpacity: Double = 1

    var body: some View {
        let shownArt = animateTransitions ? (activeArt ?? art) : art
        ZStack {
            Color.black

            if animateTransitions {
                if let prev = previousArt {
                    layerContent(for: prev)
                        .id("prev-\(previousKey)")
                }
                if let curr = shownArt {
                    layerContent(for: curr)
                        .opacity(foregroundOpacity)
                        .id("curr-\(activeKey)")
                } else if previousArt == nil {
                    WidgetPlaceholderArt()
                }
            } else {
                if let art {
                    layerContent(for: art)
                } else {
                    WidgetPlaceholderArt()
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .onAppear {
            guard animateTransitions else { return }
            activeArt = art
            activeKey = trackKey
            foregroundOpacity = 1
        }
        .onChange(of: trackKey) { _, nextKey in
            guard animateTransitions else { return }
            // Wait until incoming art exists before replacing old background so track switches never flash blank.
            guard let nextArt = art else { return }
            transitionTo(nextArt, key: nextKey)
        }
        .onChange(of: art != nil) { _, hasArt in
            guard animateTransitions, hasArt, let nextArt = art else { return }
            if nextArt.cover !== activeArt?.cover || trackKey != activeKey {
                transitionTo(nextArt, key: trackKey)
            }
        }
        .onChange(of: art?.cover) { _, newCover in
            guard animateTransitions, let newCover, let nextArt = art else { return }
            if newCover !== activeArt?.cover {
                transitionTo(nextArt, key: trackKey)
            }
        }
    }

    private func transitionTo(_ nextArt: WidgetArt, key: String) {
        if let current = activeArt, current.cover === nextArt.cover, activeKey == key {
            return
        }
        previousArt = activeArt
        previousKey = activeKey
        activeArt = nextArt
        activeKey = key
        foregroundOpacity = previousArt == nil ? 1 : 0
        withAnimation(.easeInOut(duration: 0.65)) {
            foregroundOpacity = 1
        }
    }

    @ViewBuilder
    private func layerContent(for art: WidgetArt) -> some View {
        let primary = Color(red: art.accentRed, green: art.accentGreen, blue: art.accentBlue)
        let secondary = Color(red: art.secondaryRed, green: art.secondaryGreen, blue: art.secondaryBlue)
        // Adaptive contrast adjustments so bright artwork stays readable while dark posters keep rich saturation.
        let lumAdjust = art.luminance * 0.16

        GeometryReader { proxy in
            let w = max(proxy.size.width, 1)
            let h = max(proxy.size.height, 1)
            let layout = posterLayout(for: art.softPillBody, in: CGSize(width: w, height: h))

            ZStack {
                // Layer 1A (Above slider): Recognizable lightly softened album poster framed cleanly across the card.
                Image(uiImage: art.softPillBody)
                    .resizable()
                    .widgetAccentedArt()
                    .frame(width: layout.width, height: layout.height)
                    .offset(y: layout.yOffset)
                    .saturation(1.16)
                    .contrast(1.04)
                    .frame(width: w, height: h, alignment: .top)
                    .clipped()

                // Layer 1B (At & below slider): Vertically stretched from the slider line downward with motion streaks & blur.
                Image(uiImage: art.pillDistorted)
                    .resizable()
                    .widgetAccentedArt()
                    .frame(width: layout.width, height: layout.height)
                    .offset(y: layout.yOffset)
                    .scaleEffect(x: 1.0, y: 1.22, anchor: UnitPoint(x: 0.5, y: 0.45))
                    .saturation(1.22)
                    .frame(width: w, height: h, alignment: .top)
                    .clipped()
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .clear, location: 0.46),
                                .init(color: .white.opacity(0.65), location: 0.56),
                                .init(color: .white, location: 0.68),
                                .init(color: .white, location: 1),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }

                // Layer 2A: Gentle outer-corner vignette keeping center-top poster sharp while framing edge labels.
                RadialGradient(
                    stops: [
                        .init(color: .clear, location: 0.25),
                        .init(color: secondary.opacity(0.24), location: 0.68),
                        .init(color: Color.black.opacity(0.38), location: 1),
                    ],
                    center: .init(x: 0.54, y: 0.34),
                    startRadius: 8,
                    endRadius: max(w, h) * 0.72
                )

                // Layer 2B: Minimal top header scrim, near-clear poster window, and deep moody bottom gradient below slider.
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.24 + lumAdjust), location: 0),
                        .init(color: Color.black.opacity(0.06 + lumAdjust), location: 0.26),
                        .init(color: primary.opacity(0.10), location: 0.44),
                        .init(color: secondary.opacity(0.32), location: 0.68),
                        .init(color: Color.black.opacity(0.46 + lumAdjust), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.42),
                        .init(color: secondary.opacity(0.28), location: 0.70),
                        .init(color: Color.black.opacity(0.28 + lumAdjust * 0.5), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    /// Computes aspect-fill geometry anchored at upper-center (focalY ~ 0.36) so subjects & cover typography sit cleanly above the slider.
    private func posterLayout(for image: UIImage, in container: CGSize) -> (width: CGFloat, height: CGFloat, yOffset: CGFloat) {
        let cw = max(container.width, 1)
        let ch = max(container.height, 1)
        let iw = max(image.size.width * image.scale, 1)
        let ih = max(image.size.height * image.scale, 1)
        let imageAspect = iw / ih
        let containerAspect = cw / ch
        if containerAspect > imageAspect {
            let scaledHeight = cw / imageAspect
            let overflowY = max(0, scaledHeight - ch)
            return (cw * 1.02, scaledHeight * 1.02, -overflowY * 0.24)
        } else {
            let scaledWidth = ch * imageAspect
            return (scaledWidth * 1.02, ch * 1.02, 0)
        }
    }
}

/// Dynamic Album Artwork backdrop adapter used by 4×1 Pill WidgetKit and live previews.
struct WidgetPillBackdrop: View {
    var art: WidgetArt?
    var trackKey: String = ""
    var animateTransitions: Bool = false

    var body: some View {
        DynamicArtworkBackground(art: art, trackKey: trackKey, animateTransitions: animateTransitions)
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
    /// Draws widget backgrounds directly behind foreground content over an opaque `.black` containerBackground on WidgetKit
    /// so iOS Liquid Glass wallpaper bleed-through never washes out album artwork colors.
    @ViewBuilder
    func widgetBackground<Background: View>(
        _ canvas: WidgetCanvas,
        borderOpacity: Double = 0,
        @ViewBuilder _ background: () -> Background
    ) -> some View {
        switch canvas {
        case .widgetKit:
            ZStack {
                background()
                self
            }
            .containerBackground(Color.black, for: .widget)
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
    /// Preserves true full-color album covers in iOS 18+ WidgetKit containers instead of desaturating them.
    @ViewBuilder
    func widgetAccentedArt() -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *) {
            self.widgetAccentedRenderingMode(.fullColor)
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

/// The 4×1 Dynamic Album Artwork music bar placed in the `.systemMedium` slot.
struct PillWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var style: WidgetStyle = .artwork
    var canvas: WidgetCanvas = .widgetKit
    var entryDate: Date = .now
    var interaction: PillWidgetInteraction? = nil
    var animateTransitions: Bool = false

    var body: some View {
        let face = WidgetFace(snapshot, at: entryDate)
        StyledPillContent(face: face, art: art, style: style, interaction: interaction)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .pillBackground(
                style,
                art: art,
                trackKey: snapshot?.videoId ?? "idle",
                animateTransitions: animateTransitions,
                canvas: canvas
            )
            .widgetURL(interaction == nil ? SharedConstants.openPlayerURL : nil)
    }
}
