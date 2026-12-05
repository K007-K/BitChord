// Widgets settings screen: live visual previews of Artwork, Glass, Vinyl, Minimal, and Lock Screen widgets with App Group diagnostics.

import BitChordCore
import SwiftUI
import UIKit
import WidgetKit

/// Opened from Settings → Widgets.
/// Shows live visual previews of every widget size/style, App Group status, and a manual reload trigger.
struct WidgetsScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(PlayerController.self) private var player

    @State private var selectedStyle: WidgetStyle = WidgetStyle.loadPreferred()
    @State private var selectedOneUITheme: OneUIWidgetTheme = OneUIWidgetTheme.loadPreferred()
    @State private var selectedLockStyle: LockWidgetStyle = LockWidgetStyle.loadPreferred()
    @State private var liveSnapshot: NowPlayingSnapshot?
    @State private var liveArt: WidgetArt?
    @State private var refreshNotice: String?

    private static let fallbackArt: WidgetArt? = WidgetArt.makeSampleArt()

    private static var fallbackSnapshot: NowPlayingSnapshot {
        NowPlayingSnapshot(
            videoId: "preview",
            title: "Starboy",
            artist: "The Weeknd",
            albumName: "After Hours",
            isPlaying: true,
            isLiked: true,
            shuffleEnabled: true,
            repeatMode: "OFF",
            hasNext: true,
            hasPrevious: true,
            positionMs: 88_000,
            durationMs: 248_000,
            updatedAt: .now
        )
    }

    private var previewSnapshot: NowPlayingSnapshot {
        liveSnapshot ?? Self.fallbackSnapshot
    }

    private var previewArt: WidgetArt? {
        liveSnapshot != nil ? (liveArt ?? Self.fallbackArt) : Self.fallbackArt
    }

    var body: some View {
        List {
            // MARK: - Connection status / eSign warning
            if !SharedConstants.isAppGroupAvailable {
                esignWarningSection
            } else {
                connectionStatusSection
            }

            // MARK: - Live Visual Gallery
            Section {
                Picker("Style", selection: $selectedStyle) {
                    ForEach(WidgetStyle.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.vertical, 4)

                VStack(spacing: 18) {
                    previewLabel(
                        title: liveSnapshot == nil ? "Studio Sample Preview" : "Live Track Preview",
                        detail: liveSnapshot == nil
                            ? "Play any song to preview with your active cover art"
                            : previewSnapshot.title
                    )

                    HStack(spacing: 12) {
                        widgetPreviewCard("2×2 Small") {
                            CompactWidgetView(snapshot: previewSnapshot, art: previewArt, style: selectedStyle, canvas: .inline)
                                .frame(width: 142, height: 142)
                        }
                        widgetPreviewCard("2×2 Idle") {
                            CompactWidgetView(snapshot: nil, art: nil, style: selectedStyle, canvas: .inline)
                                .frame(width: 142, height: 142)
                        }
                    }

                    widgetPreviewCard("4×2 Wide (Medium)") {
                        WideWidgetView(snapshot: previewSnapshot, art: previewArt, style: selectedStyle, canvas: .inline)
                            .frame(width: 296, height: 140)
                    }

                    widgetPreviewCard("4×1 Music Bar Pill") {
                        PillWidgetView(snapshot: previewSnapshot, art: previewArt, style: selectedStyle, canvas: .inline)
                            .frame(width: 296, height: 140)
                    }

                    widgetPreviewCard("4×4 Large Player") {
                        LargeWidgetView(snapshot: previewSnapshot, art: previewArt, style: selectedStyle, canvas: .inline)
                            .frame(width: 296, height: 296)
                    }
                }
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 0.08, green: 0.11, blue: 0.19),
                            Color(red: 0.15, green: 0.09, blue: 0.16),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                .allowsHitTesting(false)
            } header: {
                Label("Home Screen Previews", systemImage: "iphone")
                    .textCase(nil)
                    .font(.subheadline.weight(.semibold))
            } footer: {
                Text("Selecting a style above updates all Home Screen widgets set to **Match App Setting**. You can also long-press any widget and tap **Edit Widget** to override it per-widget.")
                    .font(.footnote)
            }

            // MARK: - Samsung One UI Section
            Section {
                Picker("One UI Theme", selection: $selectedOneUITheme) {
                    ForEach(OneUIWidgetTheme.allCases, id: \.self) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.vertical, 4)

                LiveOneUIWidgetShowcase(
                    theme: selectedOneUITheme,
                    fallbackSnapshot: previewSnapshot,
                    fallbackArt: previewArt,
                    onOpenOutput: { router.present(.audioOutput) }
                )
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            } header: {
                Label("Samsung One UI Styles", systemImage: "rectangle.3.group.bubble.left.fill")
                    .textCase(nil)
                    .font(.subheadline.weight(.semibold))
            } footer: {
                Text("Interactive live Samsung One UI–inspired player widgets. Long-press your Home Screen → **+** → search **BitChord** → add **One UI Player** in Small, Medium, or Large.")
                    .font(.footnote)
            }

            // MARK: - Lock Screen Previews
            Section {
                Picker("Lock Screen Style", selection: $selectedLockStyle) {
                    ForEach(LockWidgetStyle.allCases, id: \.self) { lockStyle in
                        Text(lockStyle.displayName).tag(lockStyle)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.vertical, 4)

                HStack(spacing: 18) {
                    VStack(spacing: 6) {
                        LockCircularWidgetView(snapshot: previewSnapshot, art: previewArt, lockStyle: selectedLockStyle, canvas: .inline)
                            .frame(width: 56, height: 56)
                        Text("Circular")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    VStack(spacing: 6) {
                        LockRectangularWidgetView(snapshot: previewSnapshot, art: previewArt, lockStyle: selectedLockStyle, canvas: .inline)
                            .frame(width: 214, height: 58)
                        Text("Bar")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.10, green: 0.12, blue: 0.18), Color(red: 0.05, green: 0.06, blue: 0.09)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                .allowsHitTesting(false)
            } header: {
                Label("Lock Screen Previews", systemImage: "lock.iphone")
                    .textCase(nil)
                    .font(.subheadline.weight(.semibold))
            } footer: {
                Text("Long-press your Lock Screen → **Customize** → **Lock Screen** to add and customize these widgets.")
                    .font(.footnote)
            }

            // MARK: - Reload & Diagnostics
            Section {
                Button {
                    syncAndReloadWidgets(reason: "Refreshed all widgets (\(selectedStyle.displayName))")
                } label: {
                    HStack {
                        Label("Refresh all widgets now", systemImage: "arrow.clockwise")
                        Spacer()
                        if refreshNotice != nil {
                            Text("Sent")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                        }
                    }
                }
            } footer: {
                Text(refreshNotice ?? "Widgets refresh automatically when playback changes or BitChord moves to the background.")
                    .font(.footnote)
            }
        }
        .collectionsListBottomInset()
        .navigationTitle("Widgets")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            selectedStyle = WidgetStyle.loadPreferred()
            selectedOneUITheme = OneUIWidgetTheme.loadPreferred()
            selectedLockStyle = LockWidgetStyle.loadPreferred()
            loadLiveSnapshot()
        }
        .onChange(of: selectedStyle) { _, next in
            next.savePreferred()
            syncAndReloadWidgets(reason: "Synced \(next.displayName) style to Home Screen widgets")
        }
        .onChange(of: selectedOneUITheme) { _, next in
            next.savePreferred()
            syncAndReloadWidgets(reason: "Synced \(next.displayName) theme to One UI widgets")
        }
        .onChange(of: selectedLockStyle) { _, next in
            next.savePreferred()
            syncAndReloadWidgets(reason: "Synced \(next.displayName) style to Lock Screen widgets")
        }
    }

    // MARK: - Sections

    private var connectionStatusSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Widget Data Sync Active")
                        .font(.subheadline.weight(.semibold))
                    Text("App Group: \(SharedConstants.appGroup)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let snap = liveSnapshot {
                        Text("Last synced: \(snap.title) · \(snap.artworkFileName != nil ? "Cover cached" : "Waiting for art")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("Ready — start playing any track to sync live cover & controls.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var esignWarningSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.orange)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 6) {
                    Text("App Group container unavailable")
                        .font(.subheadline.weight(.semibold))
                    Text("The signer stripped the App Group entitlement (`\(SharedConstants.appGroup)`), so iOS blocks BitChord from sharing now-playing data with its widget extension.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Use **TrollStore**, **AltStore**, or **SideStore** (and keep app extensions enabled when prompted) to preserve widget data sharing.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Link(destination: URL(string: "https://github.com/opa334/TrollStore")!) {
                            Label("TrollStore", systemImage: "arrow.up.right")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.orange)
                        }
                        Text("·").foregroundStyle(.tertiary)
                        Link(destination: URL(string: "https://altstore.io")!) {
                            Label("AltStore", systemImage: "arrow.up.right")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.blue)
                        }
                        Text("·").foregroundStyle(.tertiary)
                        Link(destination: URL(string: "https://sidestore.io")!) {
                            Label("SideStore", systemImage: "arrow.up.right")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.purple)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Helpers

    private func previewLabel(title: String, detail: String) -> some View {
        VStack(spacing: 2) {
            Text(title.uppercased())
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white.opacity(0.72))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
        }
    }

    private func widgetPreviewCard<Content: View>(_ caption: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 6) {
            content()
                .shadow(color: .black.opacity(0.32), radius: 12, y: 6)
            Text(caption)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    private func loadLiveSnapshot() {
        let snapshot = NowPlayingSnapshot.load()
        liveSnapshot = snapshot
        liveArt = WidgetArt.load(for: snapshot)
    }

    private func syncAndReloadWidgets(reason: String) {
        selectedStyle.savePreferred()
        selectedOneUITheme.savePreferred()
        selectedLockStyle.savePreferred()
        app.refreshWidgets()
        let kinds = [
            "com.music.bitchord.widget.square",
            "com.music.bitchord.widget.wide",
            "com.music.bitchord.widget.pill",
            "com.music.bitchord.widget.large",
            "com.music.bitchord.widget.oneui",
            "com.music.bitchord.widget.lock.circular",
            "com.music.bitchord.widget.lock.rectangular",
        ]
        for kind in kinds {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
        WidgetCenter.shared.reloadAllTimelines()
        loadLiveSnapshot()
        refreshNotice = reason
    }
}

/// Isolated interactive Samsung One UI showcase driven live by PlayerController (drag-to-seek, Media output, symbol animations).
private struct LiveOneUIWidgetShowcase: View {
    let theme: OneUIWidgetTheme
    let fallbackSnapshot: NowPlayingSnapshot
    let fallbackArt: WidgetArt?
    let onOpenOutput: () -> Void

    @Environment(PlayerController.self) private var player
    @State private var cachedArt: WidgetArt?

    var body: some View {
        let liveSnap = WidgetSnapshotObserver.snapshot(of: player) ?? fallbackSnapshot
        let activeArt = (player.currentSong != nil ? (cachedArt ?? WidgetArt.load(for: NowPlayingSnapshot.load())) : nil) ?? fallbackArt
        let hasRealSong = player.currentSong != nil
        let interaction: OneUIInteraction? = hasRealSong ? OneUIInteraction(
            onTogglePlayPause: { Haptics.shared.play(.select); player.togglePlayPause() },
            onPrevious: { Haptics.shared.play(.select); _ = player.previous() },
            onNext: { Haptics.shared.play(.select); _ = player.next() },
            onToggleLike: {
                Haptics.shared.play(.select)
                _ = player.toggleLike()
            },
            onToggleShuffle: { Haptics.shared.play(.select); player.toggleShuffle() },
            onSeek: { fraction in
                let total = max(player.duration, 0)
                guard total > 0 else { return }
                Haptics.shared.play(.select)
                player.seek(to: fraction * total)
            },
            onOpenOutput: {
                Haptics.shared.play(.select)
                onOpenOutput()
            }
        ) : nil

        VStack(spacing: 16) {
            VStack(spacing: 2) {
                Text("SAMSUNG ONE UI GALLERY")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.72))
                Text(hasRealSong ? "Interactive — drag slider or tap Media output" : "Play any song to control live playback")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.90))
                    .lineLimit(1)
            }

            VStack(spacing: 6) {
                OneUIMediaWidgetView(
                    snapshot: liveSnap,
                    art: activeArt,
                    family: .systemMedium,
                    theme: theme,
                    canvas: .inline,
                    entryDate: .now,
                    interaction: interaction
                )
                .frame(width: 296, height: 146)
                Text("4×2 Flagship One UI Player")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.82))
            }

            HStack(spacing: 12) {
                VStack(spacing: 6) {
                    OneUIMediaWidgetView(
                        snapshot: liveSnap,
                        art: activeArt,
                        family: .systemSmall,
                        theme: theme,
                        canvas: .inline,
                        entryDate: .now,
                        interaction: interaction
                    )
                    .frame(width: 142, height: 142)
                    Text("2×2 Compact")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.82))
                }

                VStack(spacing: 6) {
                    OneUIMediaWidgetView(
                        snapshot: nil,
                        art: nil,
                        family: .systemSmall,
                        theme: theme,
                        canvas: .inline,
                        entryDate: .now,
                        interaction: nil
                    )
                    .frame(width: 142, height: 142)
                    Text("2×2 Empty State")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.82))
                }
            }

            VStack(spacing: 6) {
                OneUIMediaWidgetView(
                    snapshot: liveSnap,
                    art: activeArt,
                    family: .systemLarge,
                    theme: theme,
                    canvas: .inline,
                    entryDate: .now,
                    interaction: interaction
                )
                .frame(width: 296, height: 296)
                Text("4×4 Large One UI Player")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.82))
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.16, green: 0.04, blue: 0.06),
                    Color(red: 0.08, green: 0.03, blue: 0.05),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .task(id: player.currentSong?.videoId) {
            // Brief wait so WidgetSnapshotObserver finishes saving high-res artwork on track skip.
            try? await Task.sleep(for: .milliseconds(250))
            cachedArt = WidgetArt.load(for: NowPlayingSnapshot.load())
        }
        .animation(.smooth(duration: 0.35), value: liveSnap.videoId)
        .animation(.smooth(duration: 0.25), value: theme)
    }
}
