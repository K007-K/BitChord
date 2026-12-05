// Style-aware Home Screen widget layouts (Artwork/Glass/Minimal, 4×4 Large) and Lock Screen widgets.

import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Style background helpers

/// A blurred, heavily-darkened cover used as the Glass-style background.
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
            Color.black.opacity(0.30)
        }
        .accessibilityHidden(true)
    }
}

/// A solid near-black card used as the Minimal-style background.
struct MinimalBackground: View {
    var body: some View {
        Color(red: 0x0F / 255, green: 0x10 / 255, blue: 0x17 / 255)
            .accessibilityHidden(true)
    }
}

/// A compact rounded-square artwork thumbnail used in Glass and Minimal styles.
struct ArtThumbnail: View {
    var art: WidgetArt?
    var size: CGFloat

    var body: some View {
        let radius = size * 0.18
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
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
        .accessibilityLabel(SharedStrings.widgetArtwork)
    }
}

// MARK: - Style background choosers

extension View {
    @ViewBuilder
    func styleBackground(
        _ style: WidgetStyle,
        art: WidgetArt?,
        band: CGFloat,
        canvas: WidgetCanvas
    ) -> some View {
        switch style {
        case .artwork:
            self.widgetBackground(canvas) { WidgetCoverBackdrop(art: art, band: band) }
        case .glass:
            self.widgetBackground(canvas) { GlassBackground(art: art) }
        case .minimal:
            self.widgetBackground(canvas) { MinimalBackground() }
        }
    }

    @ViewBuilder
    func pillBackground(
        _ style: WidgetStyle,
        art: WidgetArt?,
        canvas: WidgetCanvas
    ) -> some View {
        switch style {
        case .artwork:
            self.widgetBackground(canvas) { WidgetPillBackdrop(art: art) }
        case .glass:
            self.widgetBackground(canvas) { GlassBackground(art: art) }
        case .minimal:
            self.widgetBackground(canvas) { MinimalBackground() }
        }
    }
}

// MARK: - Compact (2×2)

struct StyledCompactContent: View {
    var face: WidgetFace
    var art: WidgetArt?
    var style: WidgetStyle

    var body: some View {
        if style == .artwork {
            VStack(spacing: 3) {
                Spacer(minLength: 0)
                Text(face.title)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 4)
                HStack(spacing: 0) {
                    WidgetControl(intent: PreviousTrackIntent(), symbol: "backward.fill",
                                  label: SharedStrings.widgetPrevious,
                                  opacity: face.opacity(.previous), isLive: face.hasTrack, glyph: 17, height: 40)
                    WidgetControl(intent: TogglePlaybackIntent(), symbol: face.toggleSymbol,
                                  label: face.toggleLabel,
                                  opacity: face.opacity(.togglePlayPause), isLive: face.hasTrack, glyph: 20, height: 40)
                    WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                  label: SharedStrings.widgetNext,
                                  opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 17, height: 40)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ArtThumbnail(art: art, size: 58)
                    .padding(.leading, 2)
                Spacer(minLength: 0)
                Text(face.title)
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(.horizontal, 4)
                HStack(spacing: 0) {
                    WidgetControl(intent: PreviousTrackIntent(), symbol: "backward.fill",
                                  label: SharedStrings.widgetPrevious,
                                  opacity: face.opacity(.previous), isLive: face.hasTrack, glyph: 14, height: 34)
                    WidgetControl(intent: TogglePlaybackIntent(), symbol: face.toggleSymbol,
                                  label: face.toggleLabel,
                                  opacity: face.opacity(.togglePlayPause), isLive: face.hasTrack, glyph: 17, height: 34)
                    WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                  label: SharedStrings.widgetNext,
                                  opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 14, height: 34)
                }
            }
            .padding(10)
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
        if style == .artwork {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(face.title)
                            .font(.system(.subheadline, weight: .semibold))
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
                    .padding(.trailing, 8)
                    WidgetControl(intent: PreviousTrackIntent(), symbol: "backward.fill",
                                  label: SharedStrings.widgetPrevious,
                                  opacity: face.opacity(.previous), isLive: face.hasTrack, glyph: 18, height: 44, fillsWidth: false)
                    WidgetControl(intent: TogglePlaybackIntent(), symbol: face.toggleSymbol,
                                  label: face.toggleLabel,
                                  opacity: face.opacity(.togglePlayPause), isLive: face.hasTrack, glyph: 22, height: 44, fillsWidth: false)
                    WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                  label: SharedStrings.widgetNext,
                                  opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 18, height: 44, fillsWidth: false)
                }
                .frame(height: 60)
                .padding(.leading, 14)
                .padding(.trailing, 4)
            }
        } else {
            HStack(spacing: 12) {
                ArtThumbnail(art: art, size: 78)
                VStack(alignment: .leading, spacing: 4) {
                    Text(face.title)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if face.hasTrack, let artist = face.artist {
                        Text(artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        WidgetControl(intent: PreviousTrackIntent(), symbol: "backward.fill",
                                      label: SharedStrings.widgetPrevious,
                                      opacity: face.opacity(.previous), isLive: face.hasTrack, glyph: 16, height: 36, fillsWidth: false)
                        WidgetControl(intent: TogglePlaybackIntent(), symbol: face.toggleSymbol,
                                      label: face.toggleLabel,
                                      opacity: face.opacity(.togglePlayPause), isLive: face.hasTrack, glyph: 20, height: 36, fillsWidth: false)
                        WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                      label: SharedStrings.widgetNext,
                                      opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 16, height: 36, fillsWidth: false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Style initializers

extension CompactWidgetView {
    init(snapshot: NowPlayingSnapshot?, art: WidgetArt?, style: WidgetStyle) {
        self.snapshot = snapshot
        self.art      = art
        self.style    = style
    }
}

extension WideWidgetView {
    init(snapshot: NowPlayingSnapshot?, art: WidgetArt?, style: WidgetStyle) {
        self.snapshot = snapshot
        self.art      = art
        self.style    = style
    }
}

extension PillWidgetView {
    init(snapshot: NowPlayingSnapshot?, art: WidgetArt?, style: WidgetStyle) {
        self.snapshot = snapshot
        self.art      = art
        self.style    = style
    }
}

// MARK: - Large Widget (4×4)

/// 4×4 large home-screen widget: big cover + full five-button transport.
struct LargeWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var style: WidgetStyle = .artwork
    var canvas: WidgetCanvas = .widgetKit

    static let band: CGFloat = 94

    var body: some View {
        let face = WidgetFace(snapshot)
        VStack(spacing: 0) {
            if style != .artwork {
                let corner: CGFloat = style == .minimal ? 18 : 14
                Rectangle()
                    .fill(.clear)
                    .overlay {
                        if let art {
                            Image(uiImage: art.cover)
                                .resizable()
                                .widgetAccentedArt()
                                .scaledToFill()
                        } else {
                            WidgetPlaceholderArt()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 14)
                    .accessibilityLabel(SharedStrings.widgetArtwork)
            } else {
                Spacer(minLength: 0)
            }

            VStack(spacing: 2) {
                Text(face.title)
                    .font(.system(.headline, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: style == .artwork ? .black.opacity(0.45) : .clear, radius: 2, y: 1)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if face.hasTrack, let artist = face.artist {
                    Text(artist)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                        .shadow(color: style == .artwork ? .black.opacity(0.35) : .clear, radius: 2, y: 1)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 0) {
                    WidgetControl(intent: ToggleLikeIntent(), symbol: face.likeSymbol,
                                  label: face.likeLabel,
                                  opacity: face.opacity(.like), isLive: face.hasTrack, glyph: 20, height: 50,
                                  isOn: face.hasTrack && face.isLiked)
                    WidgetControl(intent: PreviousTrackIntent(), symbol: "backward.fill",
                                  label: SharedStrings.widgetPrevious,
                                  opacity: face.opacity(.previous), isLive: face.hasTrack, glyph: 22, height: 50)
                    WidgetControl(intent: TogglePlaybackIntent(), symbol: face.toggleSymbol,
                                  label: face.toggleLabel,
                                  opacity: face.opacity(.togglePlayPause), isLive: face.hasTrack, glyph: 30, height: 50)
                    WidgetControl(intent: NextTrackIntent(), symbol: "forward.fill",
                                  label: SharedStrings.widgetNext,
                                  opacity: face.opacity(.next), isLive: face.hasTrack, glyph: 22, height: 50)
                    WidgetControl(intent: ToggleShuffleIntent(), symbol: "shuffle",
                                  label: face.shuffleLabel,
                                  opacity: face.opacity(.shuffle), isLive: face.hasTrack, glyph: 18, height: 50,
                                  isOn: face.hasTrack && face.shuffleEnabled)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
            .padding(.top, 8)
            .frame(height: Self.band)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .styleBackground(style, art: art, band: Self.band, canvas: canvas)
        .widgetURL(SharedConstants.openPlayerURL)
    }
}

// MARK: - Lock Screen Circular

/// Lock Screen circular widget: artwork circle (or vibrant dial) with play/pause control.
struct LockCircularWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var canvas: WidgetCanvas = .widgetKit
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let face = WidgetFace(snapshot)
        let glyph = face.hasTrack ? face.toggleSymbol : "music.note"

        let badge = ZStack {
            if renderingMode == .fullColor || canvas == .inline, let art {
                Image(uiImage: art.cover)
                    .resizable()
                    .widgetAccentedArt()
                    .scaledToFill()
                    .clipShape(Circle())
                Circle()
                    .fill(.black.opacity(0.32))
                Image(systemName: glyph)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
            } else {
                AccessoryWidgetBackground()
                Circle()
                    .strokeBorder(.white.opacity(0.25), lineWidth: 1.5)
                Image(systemName: glyph)
                    .font(.system(size: 17, weight: .bold))
                    .widgetAccentable()
            }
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

/// Lock Screen rectangular widget: mini artwork + title + artist + prev/play/next.
struct LockRectangularWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var canvas: WidgetCanvas = .widgetKit
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let face = WidgetFace(snapshot)
        HStack(spacing: 8) {
            if renderingMode == .fullColor || canvas == .inline, let art {
                Image(uiImage: art.cover)
                    .resizable()
                    .widgetAccentedArt()
                    .scaledToFill()
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(.white.opacity(0.16))
                    .frame(width: 28, height: 28)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: 12, weight: .semibold))
                            .widgetAccentable()
                    }
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(face.title)
                    .font(.system(.caption, weight: .semibold))
                    .lineLimit(1)
                if face.hasTrack, let artist = face.artist {
                    Text(artist)
                        .font(.system(.caption2))
                        .lineLimit(1)
                        .opacity(0.78)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                Button(intent: PreviousTrackIntent()) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .disabled(!face.hasTrack)

                Button(intent: TogglePlaybackIntent()) {
                    Image(systemName: face.toggleSymbol)
                        .font(.system(size: 13, weight: .bold))
                }
                .buttonStyle(.plain)
                .disabled(!face.hasTrack)

                Button(intent: NextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .disabled(!face.hasTrack)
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
                self
                    .clipShape(Circle())
            } else {
                self
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        Color(white: 0.14).opacity(0.9),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .foregroundStyle(.white)
            }
        }
    }
}
