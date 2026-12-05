// Style-aware Home Screen widget layouts (Artwork / Liquid Glass / Vinyl / Minimal, plus 4×4 Large) and Lock Screen widgets.

import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Style background helpers

/// Translucent album-tinted frost backdrop used by the Liquid Glass style.
struct GlassBackground: View {
    var art: WidgetArt?

    var body: some View {
        ZStack {
            if let art {
                Image(uiImage: art.body)
                    .resizable()
                    .widgetAccentedArt()
                    .scaledToFill()
            } else {
                WidgetPlaceholderArt()
            }
            LinearGradient(
                colors: [
                    Color.black.opacity(0.28),
                    Color.black.opacity(0.42),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .accessibilityHidden(true)
    }
}

/// Deep OLED obsidian card used by the Minimal style.
struct MinimalBackground: View {
    var body: some View {
        WidgetPalette.minimalSurface
            .accessibilityHidden(true)
    }
}

/// Compact rounded-square cover thumbnail with crisp border used across Glass and Minimal cards.
struct ArtThumbnail: View {
    var art: WidgetArt?
    var size: CGFloat
    var corner: CGFloat? = nil

    var body: some View {
        let radius = corner ?? max(8, size * 0.18)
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
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.8)
        }
        .accessibilityLabel(SharedStrings.widgetArtwork)
    }
}

/// Small crimson "BitChord" pill badge shown in Wide Liquid Glass cards.
private struct WidgetBrandPill: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "waveform")
                .font(.system(size: 8.5, weight: .bold))
            Text("BitChord")
                .font(.system(size: 9.5, weight: .bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(WidgetPalette.crimson, in: Capsule())
    }
}

// MARK: - Style background choosers

extension View {
    @ViewBuilder
    func styleBackground(
        _ style: WidgetStyle,
        art: WidgetArt?,
        band: CGFloat,
        canvas: WidgetCanvas,
        platterForLargeVinyl: Bool = false
    ) -> some View {
        switch style {
        case .artwork:
            self.widgetBackground(canvas) { WidgetCoverBackdrop(art: art, band: band) }
        case .glass:
            self.widgetBackground(canvas, borderOpacity: 0.12) { GlassBackground(art: art) }
        case .vinyl:
            if platterForLargeVinyl {
                self.widgetBackground(canvas, borderOpacity: 0.10) { VinylPlatterBackground() }
            } else {
                self.widgetBackground(canvas, borderOpacity: 0.09) { VinylSleeveBackground() }
            }
        case .minimal:
            self.widgetBackground(canvas, borderOpacity: 0.09) { MinimalBackground() }
        }
    }

    @ViewBuilder
    func pillBackground(
        _ style: WidgetStyle,
        art: WidgetArt?,
        canvas: WidgetCanvas
    ) -> some View {
        switch style {
        case .artwork, .glass:
            self.widgetBackground(canvas, borderOpacity: 0.10) { WidgetPillBackdrop(art: art) }
        case .vinyl:
            self.widgetBackground(canvas, borderOpacity: 0.09) { VinylSleeveBackground() }
        case .minimal:
            self.widgetBackground(canvas, borderOpacity: 0.09) { MinimalBackground() }
        }
    }
}

// MARK: - Compact (2×2)

struct StyledCompactContent: View {
    var face: WidgetFace
    var art: WidgetArt?
    var style: WidgetStyle

    var body: some View {
        switch style {
        case .artwork:
            VStack(alignment: .leading, spacing: 2) {
                Spacer(minLength: 0)
                Text(face.title)
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .truncationMode(.tail)
                if face.hasTrack, let artist = face.artist {
                    Text(artist)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.76))
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        .lineLimit(1)
                }
                HStack(spacing: 0) {
                    WidgetControl(intent: PreviousTrackIntent(), symbol: "backward.fill",
                                  label: SharedStrings.widgetPrevious,
                                  opacity: face.opacity(.previous), isLive: face.hasTrack, glyph: 15, height: 34)
                    WidgetControl(intent: TogglePlaybackIntent(), symbol: face.toggleSymbol,
                                  label: face.toggleLabel,
                                  opacity: face.opacity(.togglePlayPause), isLive: face.hasTrack, glyph: 19, height: 34)
                    WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                  label: SharedStrings.widgetNext,
                                  opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 15, height: 34)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)

        case .glass, .minimal:
            let isMinimal = style == .minimal
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    ArtThumbnail(art: art, size: 50, corner: 11)
                        .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
                    Spacer(minLength: 0)
                    Image(systemName: "waveform")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isMinimal ? WidgetPalette.crimson : .white.opacity(0.86))
                }
                Spacer(minLength: 4)
                Text(face.title)
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if face.hasTrack, let artist = face.artist {
                    Text(artist)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack {
                    WidgetControl(intent: PreviousTrackIntent(), symbol: "backward.fill",
                                  label: SharedStrings.widgetPrevious,
                                  opacity: face.opacity(.previous), isLive: face.hasTrack, glyph: 14, height: 32, fillsWidth: false)
                    Spacer(minLength: 0)
                    WidgetPlayControl(
                        face: face,
                        appearance: isMinimal ? .minimalCapsule(width: 44, height: 28) : .frostedCircle(size: 32),
                        glyphSize: 13
                    )
                    Spacer(minLength: 0)
                    WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                  label: SharedStrings.widgetNext,
                                  opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 14, height: 32, fillsWidth: false)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

        case .vinyl:
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer(minLength: 0)
                    VinylSleeveAndDiscView(art: art, sleeveSize: 78)
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(face.title)
                            .font(.system(.caption, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if face.hasTrack, let artist = face.artist {
                            Text(artist)
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.64))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    WidgetControl(intent: TogglePlaybackIntent(), symbol: face.toggleSymbol,
                                  label: face.toggleLabel,
                                  opacity: face.opacity(.togglePlayPause), isLive: face.hasTrack, glyph: 15, height: 28, fillsWidth: false)
                    WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                  label: SharedStrings.widgetNext,
                                  opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 13, height: 28, fillsWidth: false)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Wide (4×2)

struct StyledWideContent: View {
    var face: WidgetFace
    var art: WidgetArt?
    var style: WidgetStyle

    var body: some View {
        switch style {
        case .artwork:
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(face.title)
                            .font(.system(.subheadline, weight: .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                            .lineLimit(1)
                        if face.hasTrack, let artist = face.artist {
                            Text(artist)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.78))
                                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 6)
                    WidgetControl(intent: PreviousTrackIntent(), symbol: "backward.fill",
                                  label: SharedStrings.widgetPrevious,
                                  opacity: face.opacity(.previous), isLive: face.hasTrack, glyph: 16, height: 42, fillsWidth: false)
                    WidgetControl(intent: TogglePlaybackIntent(), symbol: face.toggleSymbol,
                                  label: face.toggleLabel,
                                  opacity: face.opacity(.togglePlayPause), isLive: face.hasTrack, glyph: 21, height: 42, fillsWidth: false)
                    WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                  label: SharedStrings.widgetNext,
                                  opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 16, height: 42, fillsWidth: false)
                }
                .frame(height: 60)
                .padding(.horizontal, 14)
            }

        case .glass, .minimal:
            let isMinimal = style == .minimal
            HStack(spacing: 14) {
                ArtThumbnail(art: art, size: 114, corner: 16)
                    .shadow(color: .black.opacity(0.38), radius: 8, y: 4)

                VStack(alignment: .leading, spacing: 5) {
                    if isMinimal {
                        HStack(spacing: 5) {
                            Image(systemName: "waveform")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(WidgetPalette.crimson)
                            Text("BitChord")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.60))
                        }
                    } else {
                        WidgetBrandPill()
                    }

                    Text(face.title)
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if face.hasTrack, let artist = face.artist {
                        Text(artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.70))
                            .lineLimit(1)
                    }

                    WidgetProgressBar(
                        progress: face.hasTrack ? face.progress : 0,
                        tint: isMinimal ? WidgetPalette.crimson : .white.opacity(0.92),
                        height: 3
                    )
                    .padding(.top, 2)

                    Spacer(minLength: 0)

                    HStack(spacing: 18) {
                        WidgetControl(intent: PreviousTrackIntent(), symbol: "backward.fill",
                                      label: SharedStrings.widgetPrevious,
                                      opacity: face.opacity(.previous), isLive: face.hasTrack, glyph: 15, height: 34, fillsWidth: false)
                        WidgetPlayControl(
                            face: face,
                            appearance: isMinimal ? .minimalCapsule(width: 44, height: 28) : .frostedCircle(size: 34),
                            glyphSize: 14
                        )
                        WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                      label: SharedStrings.widgetNext,
                                      opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 15, height: 34, fillsWidth: false)
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .vinyl:
            HStack(spacing: 12) {
                VinylSleeveAndDiscView(art: art, sleeveSize: 96)

                VStack(spacing: 6) {
                    Spacer(minLength: 0)
                    Text(face.title)
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .multilineTextAlignment(.center)
                    if face.hasTrack, let subtitle = face.subtitleWithAlbum {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                            .multilineTextAlignment(.center)
                    }
                    WidgetProgressBar(progress: face.hasTrack ? face.progress : 0, tint: .white.opacity(0.88), height: 2.5)
                        .padding(.top, 2)

                    HStack(spacing: 18) {
                        WidgetControl(intent: PreviousTrackIntent(), symbol: "backward.fill",
                                      label: SharedStrings.widgetPrevious,
                                      opacity: face.opacity(.previous), isLive: face.hasTrack, glyph: 15, height: 32, fillsWidth: false)
                        WidgetControl(intent: TogglePlaybackIntent(), symbol: face.toggleSymbol,
                                      label: face.toggleLabel,
                                      opacity: face.opacity(.togglePlayPause), isLive: face.hasTrack, glyph: 20, height: 32, fillsWidth: false)
                        WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                      label: SharedStrings.widgetNext,
                                      opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 15, height: 32, fillsWidth: false)
                    }
                    .padding(.top, 2)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Pill (4×1)

struct StyledPillContent: View {
    var face: WidgetFace
    var art: WidgetArt?
    var style: WidgetStyle

    var body: some View {
        let likeTint = (face.hasTrack && face.isLiked) ? WidgetPalette.crimson : .white.opacity(0.95)
        let likeSymbol = (face.hasTrack && face.isLiked) ? "hand.thumbsup.fill" : "hand.thumbsup"

        VStack(alignment: .leading, spacing: 0) {
            // Top bar: device output label on the left + frosted "Media output" capsule on the right.
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "smallcircle.filled.circle")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.95))
                    Text(face.outputLabel)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Text("Media output")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.24), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(.white.opacity(0.10), lineWidth: 0.6)
                    }
            }

            Spacer(minLength: 2)

            // Left-aligned title + regular artist subtitle cleanly readable over the translucent poster wash.
            VStack(alignment: .leading, spacing: 1.5) {
                Text(face.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if face.hasTrack, let artist = face.artist {
                    Text(artist)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 2)

            // Interactive wavy seekbar + tabular elapsed / duration timestamps.
            VStack(spacing: 1) {
                WidgetWavyProgressBar(
                    progress: face.hasTrack ? face.progress : 0,
                    art: style == .minimal ? nil : art,
                    isLive: face.hasTrack
                )

                HStack {
                    Text(face.elapsedText)
                    Spacer(minLength: 0)
                    Text(face.durationText)
                }
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.82))
            }

            Spacer(minLength: 2)

            // Centered 5-control transport bar matching the Material-You layout.
            HStack {
                WidgetControl(
                    intent: ToggleLikeIntent(),
                    symbol: likeSymbol,
                    label: face.likeLabel,
                    opacity: face.opacity(.like),
                    isLive: face.hasTrack,
                    glyph: 17,
                    height: 28,
                    fillsWidth: false,
                    tint: likeTint
                )
                Spacer(minLength: 0)
                WidgetControl(
                    intent: PreviousTrackIntent(),
                    symbol: "backward.end.fill",
                    label: SharedStrings.widgetPrevious,
                    opacity: face.opacity(.previous),
                    isLive: face.hasTrack,
                    glyph: 16,
                    height: 28,
                    fillsWidth: false
                )
                Spacer(minLength: 0)
                WidgetControl(
                    intent: TogglePlaybackIntent(),
                    symbol: face.toggleSymbol,
                    label: face.toggleLabel,
                    opacity: face.opacity(.togglePlayPause),
                    isLive: face.hasTrack,
                    glyph: 21,
                    height: 30,
                    fillsWidth: false
                )
                Spacer(minLength: 0)
                WidgetControl(
                    intent: NextTrackIntent(),
                    symbol: "forward.end.fill",
                    label: SharedStrings.widgetNext,
                    opacity: face.opacity(.next),
                    isLive: face.hasTrack,
                    glyph: 16,
                    height: 28,
                    fillsWidth: false
                )
                Spacer(minLength: 0)
                WidgetControl(
                    intent: ToggleShuffleIntent(),
                    symbol: "shuffle",
                    label: face.shuffleLabel,
                    opacity: face.opacity(.shuffle),
                    isLive: face.hasTrack,
                    glyph: 15,
                    height: 28,
                    fillsWidth: false,
                    pillHighlight: face.hasTrack && face.shuffleEnabled
                )
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Style initializers

extension CompactWidgetView {
    init(snapshot: NowPlayingSnapshot?, art: WidgetArt?, style: WidgetStyle) {
        self.snapshot = snapshot
        self.art = art
        self.style = style
    }
}

extension WideWidgetView {
    init(snapshot: NowPlayingSnapshot?, art: WidgetArt?, style: WidgetStyle) {
        self.snapshot = snapshot
        self.art = art
        self.style = style
    }
}

extension PillWidgetView {
    init(snapshot: NowPlayingSnapshot?, art: WidgetArt?, style: WidgetStyle) {
        self.snapshot = snapshot
        self.art = art
        self.style = style
    }
}

// MARK: - Large Widget (4×4)

/// 4×4 large home-screen widget tailored specifically for Artwork, Liquid Glass, Vinyl Turntable, and Minimal.
struct LargeWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var style: WidgetStyle = .artwork
    var canvas: WidgetCanvas = .widgetKit

    static let artworkBand: CGFloat = 114

    var body: some View {
        let face = WidgetFace(snapshot)
        let likeTint = (face.hasTrack && face.isLiked) ? WidgetPalette.crimson : .white

        Group {
            switch style {
            case .artwork:
                VStack(alignment: .leading, spacing: 6) {
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(face.title)
                            .font(.system(.title3, weight: .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                            .lineLimit(1)
                        if face.hasTrack, let subtitle = face.subtitleWithAlbum {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.76))
                                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                                .lineLimit(1)
                        }
                    }
                    WidgetProgressBar(progress: face.hasTrack ? face.progress : 0, tint: .white.opacity(0.92), height: 3)
                        .padding(.top, 2)
                    fiveButtonTransport(face: face, likeTint: likeTint, playAppearance: .solidWhiteCircle(size: 42), playGlyph: 17)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)

            case .glass:
                VStack(spacing: 10) {
                    Spacer(minLength: 2)
                    ArtThumbnail(art: art, size: 138, corner: 20)
                        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
                    Spacer(minLength: 2)
                    VStack(spacing: 2) {
                        Text(face.title)
                            .font(.system(.headline, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if face.hasTrack, let subtitle = face.subtitleWithAlbum {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                    }
                    .multilineTextAlignment(.center)
                    WidgetProgressBar(progress: face.hasTrack ? face.progress : 0, tint: .white.opacity(0.92), height: 3)
                    fiveButtonTransport(face: face, likeTint: likeTint, playAppearance: .solidWhiteCircle(size: 42), playGlyph: 17)
                }
                .padding(16)

            case .vinyl:
                VStack(spacing: 8) {
                    Spacer(minLength: 0)
                    VinylTurntableDeckView(art: art, diameter: 158)
                    Spacer(minLength: 0)
                    VStack(spacing: 2) {
                        Text(face.title)
                            .font(.system(.headline, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if face.hasTrack, let subtitle = face.subtitleWithAlbum {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }
                    }
                    .multilineTextAlignment(.center)
                    WidgetProgressBar(progress: face.hasTrack ? face.progress : 0, tint: .white.opacity(0.88), height: 3)
                    fiveButtonTransport(face: face, likeTint: likeTint, playAppearance: .frostedCircle(size: 40), playGlyph: 16)
                }
                .padding(16)

            case .minimal:
                VStack(spacing: 10) {
                    HStack {
                        Image(systemName: "waveform")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(WidgetPalette.crimson)
                        Text("BitChord")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.65))
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                    ArtThumbnail(art: art, size: 132, corner: 18)
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(face.title)
                            .font(.system(.headline, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if face.hasTrack, let subtitle = face.subtitleWithAlbum {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.66))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    WidgetProgressBar(progress: face.hasTrack ? face.progress : 0, tint: WidgetPalette.crimson, height: 3)
                    fiveButtonTransport(face: face, likeTint: likeTint, playAppearance: .minimalCapsule(width: 50, height: 34), playGlyph: 15)
                }
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .styleBackground(style, art: art, band: Self.artworkBand, canvas: canvas, platterForLargeVinyl: true)
        .widgetURL(SharedConstants.openPlayerURL)
    }

    private func fiveButtonTransport(
        face: WidgetFace,
        likeTint: Color,
        playAppearance: WidgetPlayButtonAppearance,
        playGlyph: CGFloat
    ) -> some View {
        HStack {
            WidgetControl(
                intent: ToggleLikeIntent(),
                symbol: face.likeSymbol,
                label: face.likeLabel,
                opacity: face.opacity(.like),
                isLive: face.hasTrack,
                glyph: 18,
                height: 44,
                fillsWidth: false,
                tint: likeTint
            )
            Spacer(minLength: 0)
            WidgetControl(
                intent: PreviousTrackIntent(),
                symbol: "backward.fill",
                label: SharedStrings.widgetPrevious,
                opacity: face.opacity(.previous),
                isLive: face.hasTrack,
                glyph: 18,
                height: 44,
                fillsWidth: false
            )
            Spacer(minLength: 0)
            WidgetPlayControl(face: face, appearance: playAppearance, glyphSize: playGlyph)
            Spacer(minLength: 0)
            WidgetControl(
                intent: NextTrackIntent(),
                symbol: "forward.fill",
                label: SharedStrings.widgetNext,
                opacity: face.opacity(.next),
                isLive: face.hasTrack,
                glyph: 18,
                height: 44,
                fillsWidth: false
            )
            Spacer(minLength: 0)
            WidgetControl(
                intent: ToggleShuffleIntent(),
                symbol: "shuffle",
                label: face.shuffleLabel,
                opacity: face.opacity(.shuffle),
                isLive: face.hasTrack,
                glyph: 16,
                height: 44,
                fillsWidth: false,
                pillHighlight: face.hasTrack && face.shuffleEnabled
            )
        }
        .frame(height: 44)
    }
}

// MARK: - Lock Screen Circular

/// Lock Screen circular widget: sleek native progress ring or mini vinyl gauge with crisp play/pause toggle.
struct LockCircularWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var lockStyle: LockWidgetStyle = .classic
    var canvas: WidgetCanvas = .widgetKit
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let face = WidgetFace(snapshot)
        let glyph = face.hasTrack ? face.toggleSymbol : "music.note"
        let ringProgress = face.hasTrack ? max(0.08, face.progress) : 0

        let badge = ZStack {
            if lockStyle == .vinyl {
                VinylRecordDisc(art: renderingMode == .fullColor || canvas == .inline ? art : nil, diameter: 52)
                Circle()
                    .fill(.black.opacity(0.36))
            } else {
                if canvas == .inline {
                    Circle().fill(Color.white.opacity(0.14))
                } else {
                    AccessoryWidgetBackground()
                }
            }

            Circle()
                .stroke(.white.opacity(0.20), lineWidth: 3)
                .padding(3)

            if ringProgress > 0 {
                Circle()
                    .trim(from: 0, to: ringProgress)
                    .stroke(.white.opacity(0.95), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(3)
                    .widgetAccentable()
            }

            Image(systemName: glyph)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .widgetAccentable()
        }

        Group {
            if face.hasTrack {
                Button(intent: TogglePlaybackIntent()) { badge }
                    .buttonStyle(.plain)
            } else {
                badge
            }
        }
        .lockWidgetContainer(canvas: canvas, circular: true)
        .widgetURL(SharedConstants.openPlayerURL)
        .accessibilityLabel(face.hasTrack ? face.toggleLabel : SharedStrings.widgetNothingPlayed)
    }
}

// MARK: - Lock Screen Rectangular

/// Lock Screen rectangular widget: clean thumbnail + title/artist + progress bar or transport buttons.
struct LockRectangularWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var lockStyle: LockWidgetStyle = .classic
    var canvas: WidgetCanvas = .widgetKit
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let face = WidgetFace(snapshot)
        HStack(spacing: 8) {
            if renderingMode == .fullColor || canvas == .inline, let art {
                ArtThumbnail(art: art, size: 32, corner: 7)
            } else {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(.white.opacity(0.16))
                    .frame(width: 32, height: 32)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: 13, weight: .semibold))
                            .widgetAccentable()
                    }
            }

            if lockStyle == .classic {
                VStack(alignment: .leading, spacing: 2) {
                    Text(face.title)
                        .font(.system(.caption, weight: .bold))
                        .lineLimit(1)
                    if face.hasTrack, let artist = face.artist {
                        Text(artist)
                            .font(.system(.caption2))
                            .opacity(0.75)
                            .lineLimit(1)
                    }
                    WidgetProgressBar(progress: face.hasTrack ? face.progress : 0, tint: .white.opacity(0.92), height: 2.5)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(intent: TogglePlaybackIntent()) {
                    Image(systemName: face.toggleSymbol)
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .disabled(!face.hasTrack)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(face.title)
                        .font(.system(.caption, weight: .bold))
                        .lineLimit(1)
                    HStack(spacing: 12) {
                        Button(intent: PreviousTrackIntent()) {
                            Image(systemName: "backward.fill").font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .disabled(!face.hasTrack)

                        Button(intent: TogglePlaybackIntent()) {
                            Image(systemName: face.toggleSymbol).font(.system(size: 13, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .disabled(!face.hasTrack)

                        Button(intent: NextTrackIntent()) {
                            Image(systemName: "forward.fill").font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .disabled(!face.hasTrack)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .lockWidgetContainer(canvas: canvas, circular: false)
        .widgetURL(SharedConstants.openPlayerURL)
        .accessibilityLabel(face.pillTitle)
    }
}

private extension View {
    @ViewBuilder
    func lockWidgetContainer(canvas: WidgetCanvas, circular: Bool) -> some View {
        switch canvas {
        case .widgetKit:
            containerBackground(.clear, for: .widget)
        case .inline:
            if circular {
                self.clipShape(Circle())
            } else {
                self
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        Color.white.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(.white.opacity(0.14), lineWidth: 0.8)
                    }
                    .foregroundStyle(.white)
            }
        }
    }
}
