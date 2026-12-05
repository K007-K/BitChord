// Samsung One UI–inspired music player widget views (Compact 2×2, Medium 4×2 Flagship, Large 4×4) with wavy seek slider and dual Home Screen/in-app interaction.

import AppIntents
import SwiftUI
import WidgetKit

/// Optional live SwiftUI callbacks used inside BitChord (Settings interactive gallery); nil triggers Home Screen AppIntents/Links.
struct OneUIInteraction {
    var onTogglePlayPause: () -> Void
    var onPrevious: () -> Void
    var onNext: () -> Void
    var onToggleLike: () -> Void
    var onToggleShuffle: () -> Void
    var onSeek: (Double) -> Void
    var onOpenOutput: () -> Void
}

/// Deep burgundy velvet & enlarged blurred cover backdrop matching Samsung One UI Media Output cards.
struct OneUIBackdrop: View {
    var art: WidgetArt?
    var theme: OneUIWidgetTheme

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                baseColor

                if let art {
                    Image(uiImage: art.softPillBody)
                        .resizable()
                        .widgetAccentedArt()
                        .scaledToFill()
                        .scaleEffect(1.16)
                        .contrast(1.16)
                        .saturation(theme == .burgundy ? 0.45 : 1.24)
                        .opacity(theme == .burgundy ? 0.50 : 0.72)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()

                    washOverlay(for: art)
                }

                // Soft atmospheric One UI vignette maintaining crisp AAA contrast behind white labels and wavy track.
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.10), location: 0),
                        .init(color: .black.opacity(0.16), location: 0.48),
                        .init(color: .black.opacity(0.36), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .accessibilityHidden(true)
    }

    private var baseColor: Color {
        switch theme {
        case .burgundy:
            return Color(red: 0.28, green: 0.025, blue: 0.045)
        case .dynamic:
            if let art {
                return Color(red: art.accentRed * 0.65, green: art.accentGreen * 0.65, blue: art.accentBlue * 0.65)
            }
            return Color(red: 0.24, green: 0.03, blue: 0.05)
        }
    }

    @ViewBuilder
    private func washOverlay(for art: WidgetArt) -> some View {
        switch theme {
        case .burgundy:
            RadialGradient(
                colors: [
                    Color(red: 0.56, green: 0.04, blue: 0.075).opacity(0.56),
                    Color(red: 0.34, green: 0.02, blue: 0.045).opacity(0.76),
                    Color(red: 0.20, green: 0.01, blue: 0.03).opacity(0.84),
                ],
                center: .init(x: 0.48, y: 0.35),
                startRadius: 12,
                endRadius: 240
            )
            Color(red: 0.46, green: 0.03, blue: 0.06).opacity(0.30)
        case .dynamic:
            let accent = Color(red: art.accentRed, green: art.accentGreen, blue: art.accentBlue)
            RadialGradient(
                colors: [
                    accent.opacity(0.48),
                    accent.opacity(0.72),
                    Color.black.opacity(0.45),
                ],
                center: .init(x: 0.5, y: 0.35),
                startRadius: 16,
                endRadius: 240
            )
        }
    }
}

/// Top-left circular broadcast glyph rendered crisply via vector paths to match One UI speaker badge.
private struct OneUISpeakerBeacon: View {
    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let rOuter = min(rect.width, rect.height) * 0.46
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - rOuter, y: center.y - rOuter, width: rOuter * 2, height: rOuter * 2)),
                with: .color(.white.opacity(0.95))
            )
            let rMid = rOuter * 0.62
            context.stroke(
                Path(ellipseIn: CGRect(x: center.x - rMid, y: center.y - rMid, width: rMid * 2, height: rMid * 2)),
                with: .color(Color(red: 0.35, green: 0.04, blue: 0.07)),
                lineWidth: 1.35
            )
            let rDot = rOuter * 0.24
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - rDot, y: center.y - rDot, width: rDot * 2, height: rDot * 2)),
                with: .color(Color(red: 0.35, green: 0.04, blue: 0.07))
            )
        }
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }
}

/// Interactive Samsung One UI flat-bottom wavy progress bar supporting live DragGesture inside the app and SeekTrackIntent taps on Home Screen.
struct OneUIWavyProgressBar: View {
    var progress: Double
    var theme: OneUIWidgetTheme
    var art: WidgetArt?
    var isLive: Bool
    var onSeek: ((Double) -> Void)? = nil

    @State private var dragFraction: Double?
    private static let seekFractions: [Double] = [0.06, 0.20, 0.35, 0.50, 0.65, 0.80, 0.94]

    var body: some View {
        let activeProgress = dragFraction ?? min(1, max(0, progress))
        let fillTint: Color = {
            if theme == .burgundy {
                return Color(red: 0.95, green: 0.84, blue: 0.85)
            }
            if let art {
                return Color(
                    red: min(1, 0.84 + art.accentRed * 0.24),
                    green: min(1, 0.82 + art.accentGreen * 0.16),
                    blue: min(1, 0.82 + art.accentBlue * 0.16)
                )
            }
            return Color(red: 0.95, green: 0.84, blue: 0.85)
        }()

        GeometryReader { proxy in
            let w = max(proxy.size.width, 1)
            let h = proxy.size.height
            let thumbDiameter: CGFloat = dragFraction == nil ? 13.5 : 16
            let radius = thumbDiameter * 0.5
            let usable = max(w - thumbDiameter, 1)
            let thumbX = radius + usable * activeProgress
            let trackHeight: CGFloat = 5.2
            let trackCenterY = h - 7.5
            let floorY = trackCenterY + trackHeight * 0.5

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.25))
                    .frame(width: max(0, w - thumbX), height: trackHeight)
                    .position(x: thumbX + max(0, w - thumbX) * 0.5, y: trackCenterY)

                if thumbX > 2 {
                    Canvas { context, _ in
                        let path = Self.wavyPath(upTo: thumbX, floorY: floorY, baseHeight: trackHeight)
                        context.fill(path, with: .color(fillTint))
                    }
                }

                if isLive || activeProgress > 0 {
                    Circle()
                        .fill(Color(red: 0.97, green: 0.94, blue: 0.95))
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: .black.opacity(0.24), radius: 2.5, y: 1)
                        .position(x: thumbX, y: trackCenterY)
                        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: dragFraction != nil)
                }

                if let onSeek, isLive {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let f = min(1, max(0, value.location.x / w))
                                    dragFraction = f
                                }
                                .onEnded { value in
                                    let f = min(1, max(0, value.location.x / w))
                                    dragFraction = nil
                                    onSeek(f)
                                }
                        )
                } else if isLive {
                    HStack(spacing: 0) {
                        ForEach(Self.seekFractions, id: \.self) { fraction in
                            Button(intent: SeekTrackIntent(fraction: fraction)) {
                                Color.clear
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Seek to \(Int((fraction * 100).rounded())) percent")
                        }
                    }
                }
            }
        }
        .frame(height: 20)
    }

    private static func wavyPath(upTo endX: CGFloat, floorY: CGFloat, baseHeight: CGFloat) -> Path {
        let minTopY = floorY - baseHeight
        let amp: CGFloat = 6.6
        let steps = max(20, Int((endX / 2.5).rounded()))
        let cap = min(baseHeight * 0.5, endX * 0.35)

        var path = Path()
        path.move(to: CGPoint(x: cap, y: floorY))

        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let x = t * endX
            let leftEnv = min(1, x / 18)
            let rightEnv = min(1, max(0, endX - x) / 14)
            let angle = (x / 98.0) * .pi * 2.0 - .pi * 0.5
            let crest = (sin(angle) * 0.5 + 0.5)
            let topY = minTopY - crest * amp * leftEnv * rightEnv
            if i == 0 {
                path.addQuadCurve(
                    to: CGPoint(x: x, y: topY),
                    control: CGPoint(x: 0, y: (floorY + minTopY) * 0.5)
                )
            } else {
                path.addLine(to: CGPoint(x: x, y: topY))
            }
        }

        path.addLine(to: CGPoint(x: endX, y: floorY))
        path.addLine(to: CGPoint(x: cap, y: floorY))
        path.closeSubpath()
        return path
    }
}

/// Interactive button wrapper selecting direct SwiftUI callbacks inside the app or WidgetKit AppIntents on Home Screen.
private struct OneUIActionButton<Intent: AppIntent>: View {
    var intent: Intent
    var symbol: String
    var label: String
    var opacity: Double
    var isLive: Bool
    var glyph: CGFloat
    var weight: Font.Weight = .semibold
    var tint: Color = .white
    var highlightPill: Bool = false
    var size: CGSize = CGSize(width: 34, height: 30)
    var inlineAction: (() -> Void)?

    var body: some View {
        let icon = Image(systemName: symbol)
            .font(.system(size: glyph, weight: weight))
            .foregroundStyle(tint)
            .opacity(opacity)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: size.width, height: size.height)
            .background {
                if highlightPill {
                    Capsule()
                        .fill(.white.opacity(0.18))
                        .frame(width: max(28, size.width - 4), height: 24)
                }
            }
            .contentShape(Rectangle())

        if let inlineAction {
            Button {
                inlineAction()
            } label: {
                icon
            }
            .buttonStyle(OneUIPressStyle())
            .disabled(!isLive)
            .accessibilityLabel(label)
        } else if isLive {
            Button(intent: intent) { icon }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
        } else {
            icon.accessibilityLabel(label)
        }
    }
}

private struct OneUIPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Complete responsive Samsung One UI–inspired Music Player widget supporting Compact (2×2), Flagship Medium (4×2), and Large (4×4).
struct OneUIMediaWidgetView: View {
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var family: WidgetFamily = .systemMedium
    var theme: OneUIWidgetTheme = .burgundy
    var canvas: WidgetCanvas = .widgetKit
    var entryDate: Date = .now
    var interaction: OneUIInteraction? = nil

    var body: some View {
        let face = WidgetFace(snapshot, at: entryDate)
        Group {
            switch family {
            case .systemSmall:
                compactLayout(face)
            case .systemLarge:
                largeLayout(face)
            default:
                mediumLayout(face)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .modifier(OneUIContainerModifier(art: art, theme: theme, canvas: canvas))
        .widgetURL(interaction == nil ? SharedConstants.openPlayerURL : nil)
    }

    private func mediaOutputPill(_ face: WidgetFace) -> some View {
        let pill = Text("Media output")
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.96))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.28), in: Capsule())

        return Group {
            if let onOpenOutput = interaction?.onOpenOutput {
                Button(action: onOpenOutput) { pill }
                    .buttonStyle(OneUIPressStyle())
            } else {
                Link(destination: SharedConstants.audioOutputURL) { pill }
            }
        }
        .accessibilityLabel("Media output: \(face.outputLabel)")
    }

    private func statusSubtitle(for face: WidgetFace) -> String? {
        switch face.statusKind {
        case .idle:
            return nil
        case .loading:
            return face.statusDetail ?? "Loading…"
        case .failed:
            return face.statusDetail ?? "Playback unavailable"
        case .playing, .paused, .ended:
            return face.artist
        }
    }

    // MARK: - 4×2 Flagship Reference Layout

    private func mediumLayout(_ face: WidgetFace) -> some View {
        let likeTint = (face.hasTrack && face.isLiked) ? WidgetPalette.crimson : .white.opacity(0.96)
        let likeSymbol = (face.hasTrack && face.isLiked) ? "hand.thumbsup.fill" : "hand.thumbsup"

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    OneUISpeakerBeacon()
                    Text(face.outputLabel)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)
                mediaOutputPill(face)
            }

            Spacer(minLength: 3)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(face.title)
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if face.statusKind == .loading && interaction != nil {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(.white.opacity(0.85))
                    }
                }
                if let sub = statusSubtitle(for: face) {
                    Text(sub)
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(face.statusKind == .failed ? Color(red: 1, green: 0.74, blue: 0.74) : .white.opacity(0.86))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            VStack(spacing: 1) {
                OneUIWavyProgressBar(
                    progress: face.hasTrack ? face.progress : 0,
                    theme: theme,
                    art: art,
                    isLive: face.hasTrack && face.statusKind != .failed,
                    onSeek: interaction?.onSeek
                )

                HStack {
                    Text(face.elapsedText)
                    Spacer(minLength: 0)
                    Text(face.durationText)
                }
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.84))
            }

            Spacer(minLength: 3)

            fiveButtonTransport(face: face, likeSymbol: likeSymbol, likeTint: likeTint, controlHeight: 30)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - 2×2 Compact One UI Layout

    private func compactLayout(_ face: WidgetFace) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                OneUISpeakerBeacon()
                Text(face.outputLabel)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            Spacer(minLength: 4)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(face.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white.opacity(face.hasTrack ? 1.0 : 0.72))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                if let sub = statusSubtitle(for: face) {
                    Text(sub)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            OneUIWavyProgressBar(
                progress: face.hasTrack ? face.progress : 0,
                theme: theme,
                art: art,
                isLive: face.hasTrack && face.statusKind != .failed,
                onSeek: interaction?.onSeek
            )

            Spacer(minLength: 4)

            HStack {
                OneUIActionButton(
                    intent: PreviousTrackIntent(),
                    symbol: "backward.end.fill",
                    label: SharedStrings.widgetPrevious,
                    opacity: face.opacity(.previous),
                    isLive: face.hasTrack,
                    glyph: 16,
                    inlineAction: interaction?.onPrevious
                )
                Spacer(minLength: 0)
                OneUIActionButton(
                    intent: TogglePlaybackIntent(),
                    symbol: face.toggleSymbol,
                    label: face.toggleLabel,
                    opacity: face.opacity(.togglePlayPause),
                    isLive: face.hasTrack,
                    glyph: 22,
                    weight: .bold,
                    inlineAction: interaction?.onTogglePlayPause
                )
                Spacer(minLength: 0)
                OneUIActionButton(
                    intent: NextTrackIntent(),
                    symbol: "forward.end.fill",
                    label: SharedStrings.widgetNext,
                    opacity: face.opacity(.next),
                    isLive: face.hasTrack,
                    glyph: 16,
                    inlineAction: interaction?.onNext
                )
            }
            .frame(height: 30)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - 4×4 Large One UI Layout

    private func largeLayout(_ face: WidgetFace) -> some View {
        let likeTint = (face.hasTrack && face.isLiked) ? WidgetPalette.crimson : .white.opacity(0.96)
        let likeSymbol = (face.hasTrack && face.isLiked) ? "hand.thumbsup.fill" : "hand.thumbsup"

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    OneUISpeakerBeacon()
                    Text(face.outputLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                mediaOutputPill(face)
            }

            Spacer(minLength: 10)

            HStack {
                Spacer(minLength: 0)
                ArtThumbnail(art: art, size: 112, corner: 20)
                    .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
                Spacer(minLength: 0)
            }

            Spacer(minLength: 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(face.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let sub = statusSubtitle(for: face) {
                    Text(sub)
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(.white.opacity(0.86))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            VStack(spacing: 2) {
                OneUIWavyProgressBar(
                    progress: face.hasTrack ? face.progress : 0,
                    theme: theme,
                    art: art,
                    isLive: face.hasTrack && face.statusKind != .failed,
                    onSeek: interaction?.onSeek
                )
                HStack {
                    Text(face.elapsedText)
                    Spacer(minLength: 0)
                    Text(face.durationText)
                }
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.84))
            }

            Spacer(minLength: 6)

            fiveButtonTransport(face: face, likeSymbol: likeSymbol, likeTint: likeTint, controlHeight: 36)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func fiveButtonTransport(
        face: WidgetFace,
        likeSymbol: String,
        likeTint: Color,
        controlHeight: CGFloat
    ) -> some View {
        HStack {
            OneUIActionButton(
                intent: ToggleLikeIntent(),
                symbol: likeSymbol,
                label: face.likeLabel,
                opacity: face.opacity(.like),
                isLive: face.hasTrack,
                glyph: 18.5,
                tint: likeTint,
                inlineAction: interaction?.onToggleLike
            )
            Spacer(minLength: 0)
            OneUIActionButton(
                intent: PreviousTrackIntent(),
                symbol: "backward.end.fill",
                label: SharedStrings.widgetPrevious,
                opacity: face.opacity(.previous),
                isLive: face.hasTrack,
                glyph: 17.5,
                inlineAction: interaction?.onPrevious
            )
            Spacer(minLength: 0)
            OneUIActionButton(
                intent: TogglePlaybackIntent(),
                symbol: face.toggleSymbol,
                label: face.toggleLabel,
                opacity: face.opacity(.togglePlayPause),
                isLive: face.hasTrack,
                glyph: 23.5,
                weight: .bold,
                size: CGSize(width: 40, height: controlHeight),
                inlineAction: interaction?.onTogglePlayPause
            )
            Spacer(minLength: 0)
            OneUIActionButton(
                intent: NextTrackIntent(),
                symbol: "forward.end.fill",
                label: SharedStrings.widgetNext,
                opacity: face.opacity(.next),
                isLive: face.hasTrack,
                glyph: 17.5,
                inlineAction: interaction?.onNext
            )
            Spacer(minLength: 0)
            OneUIActionButton(
                intent: ToggleShuffleIntent(),
                symbol: "shuffle",
                label: face.shuffleLabel,
                opacity: face.opacity(.shuffle),
                isLive: face.hasTrack,
                glyph: 16.5,
                highlightPill: face.hasTrack && face.shuffleEnabled,
                inlineAction: interaction?.onToggleShuffle
            )
        }
        .padding(.horizontal, 10)
        .frame(height: controlHeight)
    }
}

private struct OneUIContainerModifier: ViewModifier {
    var art: WidgetArt?
    var theme: OneUIWidgetTheme
    var canvas: WidgetCanvas

    func body(content: Content) -> some View {
        switch canvas {
        case .widgetKit:
            content.containerBackground(for: .widget) {
                OneUIBackdrop(art: art, theme: theme)
            }
        case .inline:
            content
                .background { OneUIBackdrop(art: art, theme: theme) }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(.white.opacity(0.08), lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
        }
    }
}
