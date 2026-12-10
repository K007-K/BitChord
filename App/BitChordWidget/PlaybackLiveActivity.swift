// Dynamic Island and Lock Screen Live Activity UI for BitChord playback using shared App Group cover art and AppIntents.

#if canImport(ActivityKit)
import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@available(iOS 17.0, *)
struct PlaybackLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlaybackLiveActivityAttributes.self) { context in
            PlaybackLockScreenLiveActivityView(state: context.state)
                .widgetURL(SharedConstants.openPlayerURL)
                .activityBackgroundTint(WidgetPalette.minimalSurface.opacity(0.92))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let snapshot = state.asSnapshot()
            let face = WidgetFace(snapshot, at: state.updatedAt)
            let art = WidgetArt.loadCompact(for: snapshot)
            let subtitle = liveSubtitle(for: face)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LiveActivityArtworkView(art: art, revision: state.artworkRevision, size: 50, corner: 11)
                        .padding(.leading, 4)
                        .padding(.top, 2)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 6) {
                        Image(systemName: outputSymbol(for: face.outputLabel))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.76))
                            .frame(width: 26, height: 26)
                            .background(.white.opacity(0.10), in: Circle())
                            .accessibilityHidden(true)

                        Button(intent: ToggleLikeIntent()) {
                            Image(systemName: face.likeSymbol)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(face.isLiked ? WidgetPalette.crimson : .white.opacity(0.80))
                                .frame(width: 28, height: 28)
                                .background(.white.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(face.likeLabel)
                    }
                    .padding(.trailing, 4)
                    .padding(.top, 2)
                }

                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(face.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(face.statusKind == .failed ? Color.orange : .white.opacity(0.72))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        LiveActivityProgressRow(face: face, barHeight: 4, tint: WidgetPalette.crimson)
                        LiveActivityTransportRow(face: face, buttonSize: 32, playSize: 36, compact: true)
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 4)
                }
            } compactLeading: {
                LiveActivityArtworkView(art: art, revision: state.artworkRevision, size: 22, corner: 6)
            } compactTrailing: {
                LiveActivityCompactStatus(face: face)
            } minimal: {
                LiveActivityArtworkView(art: art, revision: state.artworkRevision, size: 20, corner: 5)
            }
            .widgetURL(SharedConstants.openPlayerURL)
            .keylineTint(WidgetPalette.crimson)
        }
    }
}

// MARK: - Lock Screen Banner

@available(iOS 17.0, *)
private struct PlaybackLockScreenLiveActivityView: View {
    let state: PlaybackLiveActivityAttributes.ContentState

    var body: some View {
        let snapshot = state.asSnapshot()
        let face = WidgetFace(snapshot, at: state.updatedAt)
        let art = WidgetArt.loadCompact(for: snapshot)
        let subtitle = liveSubtitle(for: face)

        ZStack {
            WidgetPalette.minimalSurface
            if let art {
                LinearGradient(
                    colors: [
                        Color(red: art.accentRed, green: art.accentGreen, blue: art.accentBlue).opacity(0.42),
                        Color(red: art.secondaryRed, green: art.secondaryGreen, blue: art.secondaryBlue).opacity(0.22),
                        Color.black.opacity(0.28),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                LinearGradient(
                    colors: [WidgetPalette.crimson.opacity(0.20), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            VStack(spacing: 11) {
                HStack(spacing: 12) {
                    LiveActivityArtworkView(art: art, revision: state.artworkRevision, size: 48, corner: 10)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(face.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(face.statusKind == .failed ? Color.orange : .white.opacity(0.75))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: outputSymbol(for: face.outputLabel))
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(face.outputLabel)
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.10), in: Capsule())
                        .frame(maxWidth: 106, alignment: .trailing)

                        Button(intent: ToggleLikeIntent()) {
                            Image(systemName: face.likeSymbol)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(face.isLiked ? WidgetPalette.crimson : .white.opacity(0.78))
                                .frame(width: 30, height: 30)
                                .background(.white.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(face.likeLabel)
                    }
                }

                LiveActivityProgressRow(face: face, barHeight: 4.5, tint: WidgetPalette.crimson)

                LiveActivityTransportRow(face: face, buttonSize: 34, playSize: 38, compact: false)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
        }
    }
}

// MARK: - Shared Live Activity Subviews

@available(iOS 17.0, *)
private struct LiveActivityArtworkView: View {
    let art: WidgetArt?
    let revision: Int
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let art {
                Image(uiImage: art.cover)
                    .resizable()
                    .scaledToFill()
                    .id(revision)
            } else {
                ZStack {
                    LinearGradient(
                        colors: [WidgetPalette.crimson.opacity(0.85), Color(red: 0.45, green: 0.08, blue: 0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: max(10, size * 0.42), weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 0.7)
        }
        .accessibilityLabel(SharedStrings.widgetArtwork)
    }
}

@available(iOS 17.0, *)
private struct LiveActivityCompactStatus: View {
    let face: WidgetFace

    var body: some View {
        Group {
            switch face.statusKind {
            case .loading:
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.orange)
            default:
                if face.isPlaying {
                    Image(systemName: "waveform")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WidgetPalette.crimson)
                } else {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityLabel(face.toggleLabel)
    }
}

@available(iOS 17.0, *)
private struct LiveActivityProgressRow: View {
    let face: WidgetFace
    let barHeight: CGFloat
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            elapsedText
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(1)
                .fixedSize()

            progressTrack
                .frame(maxWidth: .infinity)

            Text(face.durationText)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.58))
                .lineLimit(1)
                .fixedSize()
        }
    }

    @ViewBuilder
    private var elapsedText: some View {
        if let interval = face.timerInterval {
            Text(
                timerInterval: interval,
                pauseTime: nil,
                countsDown: false,
                showsHours: interval.upperBound.timeIntervalSince(interval.lowerBound) >= 3_600
            )
        } else {
            Text(face.elapsedText)
        }
    }

    @ViewBuilder
    private var progressTrack: some View {
        // Avoid ProgressView(timerInterval:) and GeometryReader inside ActivityKit scenes:
        // SwiftUI's LinearProgressViewStyle evaluates a NaN origin inside WidgetRenderer_Activities.
        LiveActivityProgressBar(progress: face.progress, tint: tint, height: barHeight)
    }
}

/// Crash-free Capsule progress bar backed by SwiftUI Layout instead of GeometryReader or ProgressView(timerInterval:).
@available(iOS 17.0, *)
private struct LiveActivityProgressBar: View {
    let progress: Double
    let tint: Color
    let height: CGFloat

    var body: some View {
        let clamped = progress.isFinite ? min(1, max(0, progress)) : 0
        ZStack(alignment: .leading) {
            Capsule()
                .fill(.white.opacity(0.22))
            if clamped > 0 {
                LiveActivityFillLayout(fraction: clamped, height: height) {
                    Capsule()
                        .fill(tint)
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

@available(iOS 17.0, *)
private struct LiveActivityFillLayout: Layout {
    let fraction: Double
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = (proposal.width ?? 0).isFinite ? max(0, proposal.width ?? 0) : 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard bounds.width.isFinite, bounds.height.isFinite,
              bounds.width > 0, bounds.height > 0,
              let subview = subviews.first else { return }
        let safeFraction = fraction.isFinite ? min(1, max(0, fraction)) : 0
        let fillWidth = safeFraction > 0 ? min(bounds.width, max(bounds.height, bounds.width * safeFraction)) : 0
        subview.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: fillWidth, height: bounds.height)
        )
    }
}

@available(iOS 17.0, *)
private struct LiveActivityTransportRow: View {
    let face: WidgetFace
    let buttonSize: CGFloat
    let playSize: CGFloat
    let compact: Bool

    var body: some View {
        HStack(spacing: compact ? 22 : 28) {
            Button(intent: PreviousTrackIntent()) {
                Image(systemName: "backward.fill")
                    .font(.system(size: compact ? 15 : 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: buttonSize, height: buttonSize)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!face.previousEnabled)
            .opacity(face.opacity(.previous))
            .accessibilityLabel(SharedStrings.widgetPrevious)

            Button(intent: TogglePlaybackIntent()) {
                Image(systemName: face.toggleSymbol)
                    .font(.system(size: compact ? 15 : 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: playSize, height: playSize)
                    .background(WidgetPalette.crimson, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(face.toggleLabel)

            Button(intent: NextTrackIntent()) {
                Image(systemName: "forward.fill")
                    .font(.system(size: compact ? 15 : 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: buttonSize, height: buttonSize)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!face.nextEnabled)
            .opacity(face.opacity(.next))
            .accessibilityLabel(SharedStrings.widgetNext)
        }
        .frame(maxWidth: .infinity)
    }
}

private func liveSubtitle(for face: WidgetFace) -> String? {
    switch face.statusKind {
    case .failed:
        return face.statusDetail ?? face.artist
    case .loading:
        if let detail = face.statusDetail {
            return face.artist.map { "\($0) · \(detail)" } ?? detail
        }
        return face.artist
    default:
        return face.artist
    }
}

private func outputSymbol(for outputName: String) -> String {
    let lower = outputName.lowercased()
    if lower.contains("airpod") { return "airpods.gen3" }
    if lower.contains("airplay") { return "airplayaudio" }
    if lower.contains("usb") || lower.contains("dac") || lower.contains("hdmi") { return "cable.connector" }
    if lower.contains("headphone") || lower.contains("car") || lower.contains("bluetooth") { return "headphones" }
    if lower.contains("speaker") { return "speaker.wave.2.fill" }
    return "hifispeaker.fill"
}
#endif
