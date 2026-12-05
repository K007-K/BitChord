// Widgets settings screen: live visual previews of every Home Screen and Lock Screen widget, style switcher, and App Group diagnostics.

import BitChordCore
import SwiftUI
import UIKit
import WidgetKit

/// Opened from Settings → Widgets.
/// Shows live visual previews of every widget size/style, App Group status, and a manual reload trigger.
struct WidgetsScreen: View {
    @Environment(AppModel.self) private var app

    @State private var selectedStyle: WidgetStyle = .artwork
    @State private var liveSnapshot: NowPlayingSnapshot?
    @State private var liveArt: WidgetArt?
    @State private var refreshNotice: String?

    private static let fallbackArt: WidgetArt? = makeFallbackArt()

    private static var fallbackSnapshot: NowPlayingSnapshot {
        NowPlayingSnapshot(
            videoId: "preview",
            title: "Get Lucky",
            artist: "Daft Punk, Pharrell Williams",
            albumName: "Random Access Memories",
            isPlaying: true,
            isLiked: true,
            shuffleEnabled: false,
            repeatMode: "OFF",
            hasNext: true,
            hasPrevious: true,
            positionMs: 64_000,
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
                    Text("Artwork").tag(WidgetStyle.artwork)
                    Text("Glass").tag(WidgetStyle.glass)
                    Text("Minimal").tag(WidgetStyle.minimal)
                }
                .pickerStyle(.segmented)
                .padding(.vertical, 4)

                VStack(spacing: 18) {
                    previewLabel(
                        title: liveSnapshot == nil ? "Sample Preview" : "Live Track Preview",
                        detail: liveSnapshot == nil
                            ? "Play any track to preview with your active cover art"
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

                    widgetPreviewCard("4×1 Pill (Medium)") {
                        PillWidgetView(snapshot: previewSnapshot, art: previewArt, style: selectedStyle, canvas: .inline)
                            .frame(width: 296, height: 140)
                    }

                    widgetPreviewCard("4×4 Large") {
                        LargeWidgetView(snapshot: previewSnapshot, art: previewArt, style: selectedStyle, canvas: .inline)
                            .frame(width: 296, height: 296)
                    }
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 0.14, green: 0.24, blue: 0.44),
                            Color(red: 0.36, green: 0.16, blue: 0.42),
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
                Text("Long-press any widget on your Home Screen and tap **Edit Widget** to switch between **Artwork**, **Glass**, and **Minimal**.")
                    .font(.footnote)
            }

            // MARK: - Lock Screen Previews
            Section {
                HStack(spacing: 18) {
                    VStack(spacing: 6) {
                        LockCircularWidgetView(snapshot: previewSnapshot, art: previewArt, canvas: .inline)
                            .frame(width: 56, height: 56)
                        Text("Circular")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    VStack(spacing: 6) {
                        LockRectangularWidgetView(snapshot: previewSnapshot, art: previewArt, canvas: .inline)
                            .frame(width: 214, height: 56)
                        Text("Bar")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(
                        colors: [Color(white: 0.18), Color(white: 0.08)],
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
                Text("Long-press your Lock Screen → **Customize** → **Lock Screen** to add these widgets.")
                    .font(.footnote)
            }

            // MARK: - Reload & Diagnostics
            Section {
                Button {
                    app.refreshWidgets()
                    loadLiveSnapshot()
                    refreshNotice = "Reloaded timelines for \(SharedConstants.appGroup)"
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
        .onAppear { loadLiveSnapshot() }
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
                .shadow(color: .black.opacity(0.28), radius: 10, y: 5)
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

    private static func makeFallbackArt() -> WidgetArt? {
        let size = CGSize(width: 480, height: 480)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let colors = [
                UIColor(red: 0.96, green: 0.36, blue: 0.24, alpha: 1).cgColor,
                UIColor(red: 0.46, green: 0.10, blue: 0.44, alpha: 1).cgColor,
            ]
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors as CFArray,
                locations: [0, 1]
            ) {
                context.cgContext.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: size.width, y: size.height),
                    options: []
                )
            }
            UIColor(white: 1, alpha: 0.88).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 115, y: 80, width: 250, height: 250))
            UIColor(red: 0.14, green: 0.08, blue: 0.22, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 215, y: 180, width: 50, height: 50))
        }
        return WidgetArt.make(from: image)
    }
}
