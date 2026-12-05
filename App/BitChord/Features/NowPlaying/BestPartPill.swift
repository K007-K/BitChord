// Frosted-glass Best Part skip pill anchored over player artwork.
import BitChordCore
import Playback
import SwiftUI

/// Bottom-center overlay on the player sleeve holding the Best Part pill and optional Nerd Stats.
struct ArtworkFootOverlay: View {
    let song: Song
    let model: NowPlayingModel
    let rect: CGRect
    let pose: ArtworkPose
    let visible: Bool

    @Environment(PlayerController.self) private var player
    @Environment(AppModel.self) private var app
    @Environment(AppSettings.self) private var settings

    var body: some View {
        if visible && (settings.showBestPart || settings.showNerdStats) {
            VStack(spacing: 2) {
                if settings.showBestPart {
                    BestPartPill(song: song, model: model)
                        .padding(.bottom, settings.showNerdStats ? 0 : 12)
                }
                if settings.showNerdStats {
                    PlayerNerdStatsOverlay(
                        statsLine: PlayerNerdStatsText.line(PlayerQuality.snapshot(player: player)),
                        automixLine: PlayerNerdStatsText.automixLine(
                            smartFadeEnabled: settings.smartFadeEnabled,
                            inParty: model.party.inParty,
                            song: song
                        ),
                        lockArt: app.currentCanvas.diagnostic
                    )
                }
            }
            .frame(width: rect.width, height: rect.height, alignment: .bottom)
            .scaleEffect(pose.scale)
            .offset(pose.offset)
            .position(x: rect.midX, y: rect.midY)
            .dockStats()
            .transition(.opacity)
        }
    }
}

/// Interactive frosted-glass pill that jumps directly to a song's most replayed section or chorus.
struct BestPartPill: View {
    let song: Song
    let model: NowPlayingModel

    @Environment(PlayerController.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let aheadSlackMs: Int64 = 400
    private static let heardWindowMs: Int64 = 20_000

    private var currentBestPartMs: Int64? {
        model.bestPartStartMs(for: song)
    }

    private var positionMs: Int64 {
        Int64(player.position * 1_000)
    }

    private var isAhead: Bool {
        guard let targetMs = currentBestPartMs else { return false }
        return positionMs < targetMs - Self.aheadSlackMs
    }

    private var isReaching: Bool {
        guard let targetMs = currentBestPartMs else { return false }
        return positionMs >= targetMs - Self.aheadSlackMs && positionMs <= targetMs + Self.heardWindowMs
    }

    private var isVisible: Bool {
        settings.showBestPart
            && currentBestPartMs != nil
            && isAhead
            && !model.isBestPartHeard(for: song)
            && !player.isTransitioning
            && !player.controlsLocked
    }

    var body: some View {
        ZStack {
            if isVisible {
                Button(action: jumpToBestPart) {
                    HStack(spacing: 6) {
                        Image(systemName: AppSymbol.musicNote)
                            .font(.system(size: 13, weight: .semibold))
                        Text("Best Part")
                            .font(.footnote.weight(.bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 12)
                    .padding(.trailing, 14)
                    .padding(.vertical, 7)
                    .frame(minHeight: 34)
                    .background(pillBackground)
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
                    )
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.32), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Skip to the best part")
                .accessibilityIdentifier("nowPlaying.bestPart")
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            } else {
                Color.clear
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion || settings.reduceAnimation ? nil : .easeInOut(duration: 0.25), value: isVisible)
        .onChange(of: isReaching) { _, reaching in
            if reaching {
                model.markBestPartHeard(for: song)
            }
        }
    }

    @ViewBuilder
    private var pillBackground: some View {
        if settings.reduceDynamicBlur {
            Capsule().fill(Color.black.opacity(0.72))
        } else {
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(Color.black.opacity(0.18))
            }
        }
    }

    private func jumpToBestPart() {
        guard let targetMs = currentBestPartMs else { return }
        Haptics.shared.play(.tap)
        model.markBestPartHeard(for: song)
        player.seek(to: TimeInterval(targetMs) / 1_000)
    }
}
