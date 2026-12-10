// Timeline provider for static Lock Screen BitChord widgets reading NowPlayingSnapshot from the App Group.

import WidgetKit

/// One drawing of the widget: the last snapshot the app wrote, with its cover baked.
struct NowPlayingEntry: TimelineEntry {
    var date: Date
    /// Nil when nothing has played yet.
    var snapshot: NowPlayingSnapshot?
    var art: WidgetArt?
}

/// Reads what the app published to the App Group (`NowPlayingSnapshot.load()`).
///
/// The widget never asks the player directly: it is on screen while the app isn't running, and the snapshot
/// is what the app last published. The app reloads the timelines whenever what a widget shows changes
/// (track, play/pause, like, shuffle), so a single entry that never expires is enough.
struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: .now, snapshot: WidgetFace.previewSnapshot, art: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        let loaded = NowPlayingSnapshot.load()
        let liveSnapshot = (loaded?.isPausedExpired() == true) ? nil : loaded
        let art = WidgetArt.load(for: liveSnapshot)
        completion(NowPlayingEntry(date: .now, snapshot: liveSnapshot, art: art))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        let now = Date()
        let loaded = NowPlayingSnapshot.load()
        let liveSnapshot = (loaded?.isPausedExpired(at: now) == true) ? nil : loaded
        let art = WidgetArt.load(for: liveSnapshot)
        let entry = NowPlayingEntry(date: now, snapshot: liveSnapshot, art: art)
        if let snap = liveSnapshot, let expiry = snap.pauseIdleExpiryDate() {
            let idleEntry = NowPlayingEntry(date: expiry, snapshot: nil, art: nil)
            completion(Timeline(entries: [entry, idleEntry], policy: .after(expiry)))
            return
        }
        completion(Timeline(entries: [entry], policy: .never))
    }
}
