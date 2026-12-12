// Widget bundle: home-screen (2×2, 4×2, 4×1, 4×4) + lock-screen (inline, circular, rectangular) using StaticConfiguration.
import SwiftUI
import WidgetKit

@main
struct BitChordWidgetBundle: WidgetBundle {
    var body: some Widget {
        // --- Home screen (Artwork / Liquid Glass / Vinyl / Minimal) ---
        NowPlayingSquareWidget()
        NowPlayingWideWidget()
        NowPlayingPillWidget()
        NowPlayingLargeWidget()
        // --- Lock Screen (Glass Ring / Vinyl / Controls / Meter / Clean) ---
        NowPlayingLockInlineWidget()
        NowPlayingLockCircularWidget()
        NowPlayingLockRectangularWidget()
        // --- Live Activity (Dynamic Island + Lock Screen Now Playing Banner) ---
        #if canImport(ActivityKit)
        PlaybackLiveActivity()
        #endif
    }
}

// MARK: - Home Screen Widgets

/// "Now playing 2×2" – small, style configured in Settings → Widgets.
struct NowPlayingSquareWidget: Widget {
    static let kind = "com.music.bitchord.widget.square"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: NowPlayingStaticProvider()) { entry in
            CompactWidgetView(
                snapshot: entry.snapshot,
                art: entry.art,
                style: entry.style,
                entryDate: entry.date,
                idleWallpaper: entry.idleWallpaper,
                idleDimOpacity: entry.idleDimOpacity
            )
        }
        .configurationDisplayName(SharedStrings.widgetSquareLabel)
        .description(SharedStrings.widgetSquareDescription)
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
    }
}

/// "Now playing 4×2" – medium wide, style configured in Settings → Widgets.
struct NowPlayingWideWidget: Widget {
    static let kind = "com.music.bitchord.widget.wide"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: NowPlayingStaticProvider()) { entry in
            WideWidgetView(
                snapshot: entry.snapshot,
                art: entry.art,
                style: entry.style,
                entryDate: entry.date,
                idleWallpaper: entry.idleWallpaper,
                idleDimOpacity: entry.idleDimOpacity
            )
        }
        .configurationDisplayName(SharedStrings.widgetWideLabel)
        .description(SharedStrings.widgetWideDescription)
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
    }
}

/// "Now playing 4×1" – medium pill, style configured in Settings → Widgets.
struct NowPlayingPillWidget: Widget {
    static let kind = "com.music.bitchord.widget.pill"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: NowPlayingStaticProvider()) { entry in
            PillWidgetView(
                snapshot: entry.snapshot,
                art: entry.art,
                style: entry.style,
                entryDate: entry.date,
                idleWallpaper: entry.idleWallpaper,
                idleDimOpacity: entry.idleDimOpacity
            )
        }
        .configurationDisplayName(SharedStrings.widgetPillLabel)
        .description(SharedStrings.widgetPillDescription)
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
    }
}

/// "Now playing 4×4" – large, style configured in Settings → Widgets.
struct NowPlayingLargeWidget: Widget {
    static let kind = "com.music.bitchord.widget.large"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: NowPlayingStaticProvider()) { entry in
            LargeWidgetView(
                snapshot: entry.snapshot,
                art: entry.art,
                style: entry.style,
                entryDate: entry.date,
                idleWallpaper: entry.idleWallpaper,
                idleDimOpacity: entry.idleDimOpacity
            )
        }
        .configurationDisplayName(SharedStrings.widgetLargeLabel)
        .description(SharedStrings.widgetLargeDescription)
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
    }
}

// MARK: - Lock Screen Widgets

/// Lock Screen inline – track & artist line rendered above the Lock Screen clock.
struct NowPlayingLockInlineWidget: Widget {
    static let kind = "com.music.bitchord.widget.lock.inline"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: LockNowPlayingStaticProvider()) { entry in
            LockInlineWidgetView(snapshot: entry.snapshot, lockStyle: entry.lockStyle, entryDate: entry.date)
        }
        .configurationDisplayName(SharedStrings.widgetLockInlineLabel)
        .description(SharedStrings.widgetLockInlineDescription)
        .supportedFamilies([.accessoryInline])
    }
}

/// Lock Screen circular – progress ring or vinyl/telemetry complication with play/pause toggle.
struct NowPlayingLockCircularWidget: Widget {
    static let kind = "com.music.bitchord.widget.lock.circular"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: LockNowPlayingStaticProvider()) { entry in
            LockCircularWidgetView(snapshot: entry.snapshot, art: entry.art, lockStyle: entry.lockStyle, entryDate: entry.date)
        }
        .configurationDisplayName(SharedStrings.widgetLockCircularLabel)
        .description(SharedStrings.widgetLockCircularDescription)
        .supportedFamilies([.accessoryCircular])
        .contentMarginsDisabled()
    }
}

/// Lock Screen rectangular – track, artwork, live progress bar, and playback controls.
struct NowPlayingLockRectangularWidget: Widget {
    static let kind = "com.music.bitchord.widget.lock.rectangular"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: LockNowPlayingStaticProvider()) { entry in
            LockRectangularWidgetView(snapshot: entry.snapshot, art: entry.art, lockStyle: entry.lockStyle, entryDate: entry.date)
        }
        .configurationDisplayName(SharedStrings.widgetLockRectangularLabel)
        .description(SharedStrings.widgetLockRectangularDescription)
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - Static Timeline Providers

/// Static timeline provider reading the active style and idle wallpaper slot from App Group preferences.
struct NowPlayingStaticProvider: TimelineProvider {
    typealias Entry = NowPlayingStyleEntry

    func placeholder(in context: Context) -> NowPlayingStyleEntry {
        // Keep placeholder instant with zero disk I/O or CoreImage work so WidgetKit never stalls or hits Jetsam.
        NowPlayingStyleEntry(
            snapshot: WidgetFace.previewSnapshot,
            art: nil,
            style: WidgetStyle.loadPreferred()
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingStyleEntry) -> Void) {
        let style = WidgetStyle.loadPreferred()
        let live = NowPlayingSnapshot.load()
        if context.isPreview {
            let previewArt = WidgetArt.load(for: live) ?? (live == nil ? WidgetArt.sharedSampleArt : nil)
            completion(NowPlayingStyleEntry(
                snapshot: live ?? WidgetFace.previewSnapshot,
                art: previewArt,
                style: style
            ))
            return
        }
        let art = WidgetArt.load(for: live)
        let wallpaperConfig = WidgetWallpaperConfig.load()
        let idleCrop: UIImage? = if live == nil {
            WidgetWallpaperStore.loadCroppedWallpaper(
                size: Self.wallpaperSize(for: context.family),
                config: wallpaperConfig
            )
        } else {
            nil
        }
        completion(NowPlayingStyleEntry(
            snapshot: live,
            art: art,
            style: style,
            idleWallpaper: live == nil ? idleCrop : nil,
            idleDimOpacity: wallpaperConfig.dimOpacity
        ))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingStyleEntry>) -> Void) {
        let now = Date()
        let liveSnapshot = NowPlayingSnapshot.load()
        let art = WidgetArt.load(for: liveSnapshot)
        let style = WidgetStyle.loadPreferred()

        let wallpaperConfig = WidgetWallpaperConfig.load()
        let idleCrop: UIImage? = if liveSnapshot == nil {
            WidgetWallpaperStore.loadCroppedWallpaper(
                size: Self.wallpaperSize(for: context.family),
                config: wallpaperConfig
            )
        } else {
            nil
        }

        // Emit compact 8s timeline steps (capped at 12 entries) to keep archive size and Jetsam memory tiny.
        let status = liveSnapshot?.playbackStatus
        let activelyPlaying = (status != "resolving" && status != "buffering" && status != "failed" && status != "ended")
        if let snap = liveSnapshot, snap.isPlaying, snap.durationMs > 0, activelyPlaying {
            let elapsedAtNow = max(0, Double(snap.positionMs) / 1_000 + max(0, now.timeIntervalSince(snap.updatedAt)))
            let remainingSeconds = max(0, Double(snap.durationMs) / 1_000 - elapsedAtNow)
            let stepSeconds: TimeInterval = 8
            let stepsNeeded = max(1, Int(ceil(remainingSeconds / stepSeconds)) + 1)
            let count = min(12, stepsNeeded)
            let entries = (0..<count).map { step in
                NowPlayingStyleEntry(
                    date: now.addingTimeInterval(TimeInterval(step) * stepSeconds),
                    snapshot: snap,
                    art: art,
                    style: style
                )
            }
            completion(Timeline(entries: entries, policy: .atEnd))
            return
        }

        let entry = NowPlayingStyleEntry(
            date: now,
            snapshot: liveSnapshot,
            art: art,
            style: style,
            idleWallpaper: liveSnapshot == nil ? idleCrop : nil,
            idleDimOpacity: wallpaperConfig.dimOpacity
        )
        completion(Timeline(entries: [entry], policy: .never))
    }

    private static func wallpaperSize(for family: WidgetFamily) -> WidgetWallpaperSize {
        switch family {
        case .systemSmall: return .small
        case .systemLarge, .systemExtraLarge: return .large
        default: return .medium
        }
    }
}

/// Timeline entry carrying both the now-playing snapshot and chosen Home Screen style.
struct NowPlayingStyleEntry: TimelineEntry {
    var date: Date = .now
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var style: WidgetStyle
    var idleWallpaper: UIImage? = nil
    var idleDimOpacity: Double = 0.16
}

/// Static timeline provider reading the active Lock Screen widget layout style from App Group preferences.
struct LockNowPlayingStaticProvider: TimelineProvider {
    typealias Entry = LockNowPlayingStyleEntry

    func placeholder(in context: Context) -> LockNowPlayingStyleEntry {
        LockNowPlayingStyleEntry(
            snapshot: WidgetFace.previewSnapshot,
            art: nil,
            lockStyle: LockWidgetStyle.loadPreferred()
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (LockNowPlayingStyleEntry) -> Void) {
        let lockStyle = LockWidgetStyle.loadPreferred()
        let live = NowPlayingSnapshot.load()
        if context.isPreview {
            let art = context.family == .accessoryInline
                ? nil
                : (WidgetArt.loadCompact(for: live) ?? (live == nil ? WidgetArt.sharedSampleArt : nil))
            completion(LockNowPlayingStyleEntry(snapshot: live ?? WidgetFace.previewSnapshot, art: art, lockStyle: lockStyle))
            return
        }
        let art = context.family == .accessoryInline ? nil : WidgetArt.loadCompact(for: live)
        completion(LockNowPlayingStyleEntry(snapshot: live, art: art, lockStyle: lockStyle))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LockNowPlayingStyleEntry>) -> Void) {
        let now = Date()
        let liveSnapshot = NowPlayingSnapshot.load()
        let art = context.family == .accessoryInline ? nil : WidgetArt.loadCompact(for: liveSnapshot)
        let lockStyle = LockWidgetStyle.loadPreferred()

        // Emit compact stepped entries while actively playing so Lock Screen rings and bars advance cleanly.
        let status = liveSnapshot?.playbackStatus
        let activelyPlaying = (status != "resolving" && status != "buffering" && status != "failed" && status != "ended")
        if let snap = liveSnapshot, snap.isPlaying, snap.durationMs > 0, activelyPlaying {
            let elapsedAtNow = max(0, Double(snap.positionMs) / 1_000 + max(0, now.timeIntervalSince(snap.updatedAt)))
            let remainingSeconds = max(0, Double(snap.durationMs) / 1_000 - elapsedAtNow)
            let stepSeconds: TimeInterval = 10
            let stepsNeeded = max(1, Int(ceil(remainingSeconds / stepSeconds)) + 1)
            let count = min(12, stepsNeeded)
            let entries = (0..<count).map { step in
                LockNowPlayingStyleEntry(
                    date: now.addingTimeInterval(TimeInterval(step) * stepSeconds),
                    snapshot: snap,
                    art: art,
                    lockStyle: lockStyle
                )
            }
            completion(Timeline(entries: entries, policy: .atEnd))
            return
        }

        let entry = LockNowPlayingStyleEntry(date: now, snapshot: liveSnapshot, art: art, lockStyle: lockStyle)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

/// Timeline entry carrying the now-playing snapshot and Lock Screen layout style.
struct LockNowPlayingStyleEntry: TimelineEntry {
    var date: Date = .now
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var lockStyle: LockWidgetStyle
}
