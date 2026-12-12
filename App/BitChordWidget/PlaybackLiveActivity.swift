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
                .activityBackgroundTint(.black.opacity(0.45))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let snapshot = state.asSnapshot()
            let face = WidgetFace(snapshot, at: state.updatedAt)
            let art = WidgetArt.loadCompact(for: snapshot)
            let subtitle = liveSubtitle(for: face)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LiveActivityArtworkView(art: art, revision: state.artworkRevision, size: 50, corner: 12)
                        .padding(.leading, 4)
                        .padding(.top, 2)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 8) {
                        Button(intent: ToggleLikeIntent()) {
                            Image(systemName: face.likeSymbol)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(face.isLiked ? .white : .white.opacity(0.75))
                                .frame(width: 28, height: 28)
                                .background(.white.opacity(face.isLiked ? 0.22 : 0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(face.likeLabel)

                        Image(systemName: outputSymbol(for: face.outputLabel))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.76))
                            .frame(width: 28, height: 28)
                            .background(.white.opacity(0.12), in: Circle())
                            .accessibilityHidden(true)
                    }
                    .padding(.trailing, 4)
                    .padding(.top, 2)
                }

                DynamicIslandExpandedRegion(.center) {
                    LiveActivityTrackLabels(
                        face: face,
                        subtitle: subtitle,
                        alignment: .center,
                        subtitleOpacity: 0.66
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        LiveActivityProgressRow(face: face, barHeight: 3.5, tint: .white.opacity(0.92))
                        LiveActivityTransportRow(face: face, compact: true)
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
                }
            } compactLeading: {
                LiveActivityArtworkView(art: art, revision: state.artworkRevision, size: 22, corner: 6)
            } compactTrailing: {
                LiveActivityCompactStatus(face: face)
            } minimal: {
                LiveActivityArtworkView(art: art, revision: state.artworkRevision, size: 20, corner: 5)
            }
            .widgetURL(SharedConstants.openPlayerURL)
            .keylineTint(.white.opacity(0.32))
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
            if let art {
                LinearGradient(
                    colors: [
                        Color(red: art.accentRed, green: art.accentGreen, blue: art.accentBlue).opacity(0.34),
                        Color(red: art.secondaryRed, green: art.secondaryGreen, blue: art.secondaryBlue).opacity(0.18),
                        Color.black.opacity(0.28),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                Color.black.opacity(0.30)
            }

            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    LiveActivityArtworkView(art: art, revision: state.artworkRevision, size: 50, corner: 11)

                    LiveActivityTrackLabels(
                        face: face,
                        subtitle: subtitle,
                        alignment: .leading,
                        subtitleOpacity: 0.68
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 8) {
                        Button(intent: ToggleLikeIntent()) {
                            Image(systemName: face.likeSymbol)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(face.isLiked ? .white : .white.opacity(0.82))
                                .frame(width: 30, height: 30)
                                .background(.white.opacity(face.isLiked ? 0.22 : 0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(face.likeLabel)

                        Image(systemName: outputSymbol(for: face.outputLabel))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.76))
                            .frame(width: 30, height: 30)
                            .background(.white.opacity(0.12), in: Circle())
                            .accessibilityLabel(face.outputLabel)
                    }
                }

                LiveActivityProgressRow(face: face, barHeight: 4, tint: .white.opacity(0.92))

                LiveActivityTransportRow(face: face, compact: false)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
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
                        .foregroundStyle(.white.opacity(0.92))
                } else {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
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
            // Static synced timestamps avoid DynamicIslandExpandedRegion(.bottom) collapsing during Text(timerInterval:) updates.
            Text(face.elapsedText)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.68))
                .lineLimit(1)

            LiveActivityProgressBar(progress: face.progress, tint: tint, height: barHeight)
                .frame(maxWidth: .infinity)

            Text(face.durationText)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.54))
                .lineLimit(1)
        }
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
    let compact: Bool

    var body: some View {
        let sideSize: CGFloat = compact ? 34 : 36
        let centerSize: CGFloat = compact ? 38 : 42

        HStack(spacing: compact ? 30 : 36) {
            Button(intent: PreviousTrackIntent()) {
                Image(systemName: "backward.fill")
                    .font(.system(size: compact ? 16 : 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: sideSize, height: sideSize)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!face.previousEnabled)
            .opacity(face.opacity(.previous))
            .accessibilityLabel(SharedStrings.widgetPrevious)

            Button(intent: TogglePlaybackIntent()) {
                Image(systemName: face.toggleSymbol)
                    .font(.system(size: compact ? 22 : 24, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: centerSize, height: centerSize)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(face.toggleLabel)

            Button(intent: NextTrackIntent()) {
                Image(systemName: "forward.fill")
                    .font(.system(size: compact ? 16 : 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: sideSize, height: sideSize)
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

private struct LiveActivityTrackLabels: View {
    let face: WidgetFace
    let subtitle: String?
    let alignment: HorizontalAlignment
    let subtitleOpacity: Double

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            HStack(spacing: 4) {
                Text(face.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if face.isExplicit {
                    Image(systemName: face.explicitSymbol)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.78))
                        .fixedSize()
                        .accessibilityLabel("Explicit")
                }
            }
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(face.statusKind == .failed ? Color.orange : .white.opacity(subtitleOpacity))
                    .lineLimit(1)
            }
        }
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
