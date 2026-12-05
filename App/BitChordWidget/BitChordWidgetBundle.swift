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
            PillWidgetView(snapshot: entry.snapshot, art: entry.art, style: entry.style)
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
        NowPlayingIntentEntry(snapshot: WidgetFace.previewSnapshot, art: nil, style: .artwork)
    }

    func snapshot(for configuration: WidgetStyleIntent, in context: Context) async -> NowPlayingIntentEntry {
        if context.isPreview {
            return NowPlayingIntentEntry(snapshot: WidgetFace.previewSnapshot, art: nil, style: configuration.resolvedStyle)
        }
        let liveSnapshot = NowPlayingSnapshot.load()
        let art = WidgetArt.load(for: liveSnapshot)
        return NowPlayingIntentEntry(snapshot: liveSnapshot, art: art, style: configuration.resolvedStyle)
    }

    func timeline(for configuration: WidgetStyleIntent, in context: Context) async -> Timeline<NowPlayingIntentEntry> {
        let liveSnapshot = NowPlayingSnapshot.load()
        let art = WidgetArt.load(for: liveSnapshot)
        let entry = NowPlayingIntentEntry(snapshot: liveSnapshot, art: art, style: configuration.resolvedStyle)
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
        LockNowPlayingIntentEntry(snapshot: WidgetFace.previewSnapshot, art: nil, lockStyle: .classic)
    }

    func snapshot(for configuration: LockWidgetStyleIntent, in context: Context) async -> LockNowPlayingIntentEntry {
        if context.isPreview {
            return LockNowPlayingIntentEntry(snapshot: WidgetFace.previewSnapshot, art: nil, lockStyle: configuration.resolvedStyle)
        }
        let liveSnapshot = NowPlayingSnapshot.load()
        let art = WidgetArt.load(for: liveSnapshot)
        return LockNowPlayingIntentEntry(snapshot: liveSnapshot, art: art, lockStyle: configuration.resolvedStyle)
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
