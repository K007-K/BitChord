// Widget bundle: home-screen (2×2, 4×2, 4×1, 4×4) + lock-screen (circular, rectangular) with style intents.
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
        NowPlayingOneUIWidget()
        // --- Lock Screen (Glass Ring / Vinyl & Controls) ---
        NowPlayingLockCircularWidget()
        NowPlayingLockRectangularWidget()
    }
}

// MARK: - Home Screen Widgets

/// "Now playing 2×2" – small, style-customisable.
struct NowPlayingSquareWidget: Widget {
    static let kind = "com.music.bitchord.widget.square"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: WidgetStyleIntent.self, provider: NowPlayingIntentProvider()) { entry in
            CompactWidgetView(snapshot: entry.snapshot, art: entry.art, style: entry.style)
        }
        .configurationDisplayName(SharedStrings.widgetSquareLabel)
        .description(SharedStrings.widgetSquareDescription)
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

/// "Now playing 4×2" – medium wide, style-customisable.
struct NowPlayingWideWidget: Widget {
    static let kind = "com.music.bitchord.widget.wide"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: WidgetStyleIntent.self, provider: NowPlayingIntentProvider()) { entry in
            WideWidgetView(snapshot: entry.snapshot, art: entry.art, style: entry.style)
        }
        .configurationDisplayName(SharedStrings.widgetWideLabel)
        .description(SharedStrings.widgetWideDescription)
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

/// "Now playing 4×1" – medium pill, style-customisable.
struct NowPlayingPillWidget: Widget {
    static let kind = "com.music.bitchord.widget.pill"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: WidgetStyleIntent.self, provider: NowPlayingIntentProvider()) { entry in
            PillWidgetView(snapshot: entry.snapshot, art: entry.art, style: entry.style, entryDate: entry.date)
        }
        .configurationDisplayName(SharedStrings.widgetPillLabel)
        .description(SharedStrings.widgetPillDescription)
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

/// "Now playing 4×4" – large, style-customisable.
struct NowPlayingLargeWidget: Widget {
    static let kind = "com.music.bitchord.widget.large"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: WidgetStyleIntent.self, provider: NowPlayingIntentProvider()) { entry in
            LargeWidgetView(snapshot: entry.snapshot, art: entry.art, style: entry.style)
        }
        .configurationDisplayName(SharedStrings.widgetLargeLabel)
        .description(SharedStrings.widgetLargeDescription)
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

/// "One UI Player" – Samsung One UI–inspired adaptive widget (Small, Medium Flagship, Large).
struct NowPlayingOneUIWidget: Widget {
    static let kind = "com.music.bitchord.widget.oneui"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: OneUIWidgetConfigurationIntent.self, provider: OneUIIntentProvider()) { entry in
            OneUIWidgetFamilyHost(entry: entry)
        }
        .configurationDisplayName("One UI Player")
        .description("Samsung One UI–inspired player with crimson blurred cover, wavy seekbar, and Media output.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct OneUIIntentProvider: AppIntentTimelineProvider {
    typealias Intent = OneUIWidgetConfigurationIntent
    typealias Entry = OneUIIntentEntry

    func placeholder(in context: Context) -> OneUIIntentEntry {
        let live = NowPlayingSnapshot.load()
        return OneUIIntentEntry(
            snapshot: live ?? WidgetFace.previewSnapshot,
            art: WidgetArt.load(for: live) ?? WidgetArt.makeSampleArt(),
            theme: OneUIWidgetTheme.loadPreferred()
        )
    }

    func snapshot(for configuration: OneUIWidgetConfigurationIntent, in context: Context) async -> OneUIIntentEntry {
        let live = NowPlayingSnapshot.load()
        let snapshot = live ?? WidgetFace.previewSnapshot
        let art = WidgetArt.load(for: live) ?? WidgetArt.makeSampleArt()
        return OneUIIntentEntry(snapshot: snapshot, art: art, theme: configuration.resolvedTheme)
    }

    func timeline(for configuration: OneUIWidgetConfigurationIntent, in context: Context) async -> Timeline<OneUIIntentEntry> {
        let liveSnapshot = NowPlayingSnapshot.load()
        let art = WidgetArt.load(for: liveSnapshot)
        let theme = configuration.resolvedTheme
        let now = Date()

        if let snap = liveSnapshot, snap.isPlaying, snap.durationMs > 0 {
            let entries = (0..<12).map { step in
                OneUIIntentEntry(
                    date: now.addingTimeInterval(TimeInterval(step * 5)),
                    snapshot: snap,
                    art: art,
                    theme: theme
                )
            }
            return Timeline(entries: entries, policy: .never)
        }

        return Timeline(entries: [OneUIIntentEntry(date: now, snapshot: liveSnapshot, art: art, theme: theme)], policy: .never)
    }
}

private struct OneUIIntentEntry: TimelineEntry {
    var date: Date = .now
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var theme: OneUIWidgetTheme
}

private struct OneUIWidgetFamilyHost: View {
    var entry: OneUIIntentEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        OneUIMediaWidgetView(
            snapshot: entry.snapshot,
            art: entry.art,
            family: family,
            theme: entry.theme,
            canvas: .widgetKit,
            entryDate: entry.date
        )
    }
}

// MARK: - Lock Screen Widgets

/// Lock Screen circular – progress ring or mini vinyl gauge with play/pause toggle.
struct NowPlayingLockCircularWidget: Widget {
    static let kind = "com.music.bitchord.widget.lock.circular"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: LockWidgetStyleIntent.self, provider: LockNowPlayingIntentProvider()) { entry in
            LockCircularWidgetView(snapshot: entry.snapshot, art: entry.art, lockStyle: entry.lockStyle)
        }
        .configurationDisplayName(SharedStrings.widgetLockCircularLabel)
        .description(SharedStrings.widgetLockCircularDescription)
        .supportedFamilies([.accessoryCircular])
    }
}

/// Lock Screen rectangular – track, artist, progress bar, and playback toggle/controls.
struct NowPlayingLockRectangularWidget: Widget {
    static let kind = "com.music.bitchord.widget.lock.rectangular"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: LockWidgetStyleIntent.self, provider: LockNowPlayingIntentProvider()) { entry in
            LockRectangularWidgetView(snapshot: entry.snapshot, art: entry.art, lockStyle: entry.lockStyle)
        }
        .configurationDisplayName(SharedStrings.widgetLockRectangularLabel)
        .description(SharedStrings.widgetLockRectangularDescription)
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - Intent Providers

/// Timeline provider wired to `WidgetStyleIntent`.
struct NowPlayingIntentProvider: AppIntentTimelineProvider {
    typealias Intent = WidgetStyleIntent
    typealias Entry = NowPlayingIntentEntry

    func placeholder(in context: Context) -> NowPlayingIntentEntry {
        let live = NowPlayingSnapshot.load()
        return NowPlayingIntentEntry(
            snapshot: live ?? WidgetFace.previewSnapshot,
            art: WidgetArt.load(for: live) ?? WidgetArt.makeSampleArt(),
            style: WidgetStyle.loadPreferred()
        )
    }

    func snapshot(for configuration: WidgetStyleIntent, in context: Context) async -> NowPlayingIntentEntry {
        let live = NowPlayingSnapshot.load()
        let snapshot = live ?? WidgetFace.previewSnapshot
        let art = WidgetArt.load(for: live) ?? WidgetArt.makeSampleArt()
        return NowPlayingIntentEntry(snapshot: snapshot, art: art, style: configuration.resolvedStyle)
    }

    func timeline(for configuration: WidgetStyleIntent, in context: Context) async -> Timeline<NowPlayingIntentEntry> {
        let liveSnapshot = NowPlayingSnapshot.load()
        let art = WidgetArt.load(for: liveSnapshot)
        let style = configuration.resolvedStyle
        let now = Date()

        // Emit incremental entries while playing so timestamps & wavy progress bar advance live.
        if let snap = liveSnapshot, snap.isPlaying, snap.durationMs > 0 {
            let entries = (0..<12).map { step in
                NowPlayingIntentEntry(
                    date: now.addingTimeInterval(TimeInterval(step * 5)),
                    snapshot: snap,
                    art: art,
                    style: style
                )
            }
            return Timeline(entries: entries, policy: .never)
        }

        let entry = NowPlayingIntentEntry(date: now, snapshot: liveSnapshot, art: art, style: style)
        return Timeline(entries: [entry], policy: .never)
    }
}

/// Timeline entry carrying both the now-playing snapshot and chosen Home Screen style.
struct NowPlayingIntentEntry: TimelineEntry {
    var date: Date = .now
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var style: WidgetStyle
}

/// Timeline provider wired to `LockWidgetStyleIntent`.
struct LockNowPlayingIntentProvider: AppIntentTimelineProvider {
    typealias Intent = LockWidgetStyleIntent
    typealias Entry = LockNowPlayingIntentEntry

    func placeholder(in context: Context) -> LockNowPlayingIntentEntry {
        let live = NowPlayingSnapshot.load()
        return LockNowPlayingIntentEntry(
            snapshot: live ?? WidgetFace.previewSnapshot,
            art: WidgetArt.load(for: live) ?? WidgetArt.makeSampleArt(),
            lockStyle: LockWidgetStyle.loadPreferred()
        )
    }

    func snapshot(for configuration: LockWidgetStyleIntent, in context: Context) async -> LockNowPlayingIntentEntry {
        let live = NowPlayingSnapshot.load()
        let snapshot = live ?? WidgetFace.previewSnapshot
        let art = WidgetArt.load(for: live) ?? WidgetArt.makeSampleArt()
        return LockNowPlayingIntentEntry(snapshot: snapshot, art: art, lockStyle: configuration.resolvedStyle)
    }

    func timeline(for configuration: LockWidgetStyleIntent, in context: Context) async -> Timeline<LockNowPlayingIntentEntry> {
        let liveSnapshot = NowPlayingSnapshot.load()
        let art = WidgetArt.load(for: liveSnapshot)
        let entry = LockNowPlayingIntentEntry(snapshot: liveSnapshot, art: art, lockStyle: configuration.resolvedStyle)
        return Timeline(entries: [entry], policy: .never)
    }
}

/// Timeline entry carrying the now-playing snapshot and Lock Screen layout style.
struct LockNowPlayingIntentEntry: TimelineEntry {
    var date: Date = .now
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
    var lockStyle: LockWidgetStyle
}
