import BitChordCore
import Foundation
import Lyrics
import Observation

/// The lyrics for whatever is playing, owned by the app rather than by the player screen
/// (Android: the lyrics state in `MainViewModel`, fed by the `LaunchedEffect` in MainActivity's
/// app composable).
///
/// The lookup starts when the *track* changes, not when the player opens: by the time the
/// listener opens Now Playing the lines are usually there already, and closing and reopening the
/// player finds the same session with the same lines, instead of a new one showing the loading
/// placeholder again. One session per track: it is replaced when the track changes (so nothing of
/// the last track's lookup, provider choice or manual fetches can reach the new one) and kept for
/// as long as the track is current. The Now Playing strip, the lyrics panel and the provider sheet
/// all read ``session``.
@MainActor
@Observable
final class CurrentTrackLyrics {
    /// The current track's lyrics.
    private(set) var session: LyricsSession
    /// Which track ``session`` belongs to.
    @ObservationIgnored private(set) var trackId: String?

    @ObservationIgnored private let makeSession: @MainActor () -> LyricsSession
    @ObservationIgnored private var tracker: ChangeTracker?

    /// Only changes to the effective order of enabled sources require a new lookup.
    struct Key: Equatable {
        var videoId: String?
        // Re-importing a missing track can restore its file without changing its ID or length.
        var fileURL: URL?
        var playerDurationMs: Int
        var syncedLyrics: Bool
        var lyricsSources: [String]
        var prioritizeSyllableSync: Bool
        var recording: String?
        var betterLyricsExpiry: Date?
    }

    init(makeSession: @escaping @MainActor () -> LyricsSession) {
        self.makeSession = makeSession
        session = makeSession()
    }

    convenience init(repository: LyricsRepository) {
        self.init { LyricsSession(repository: repository) }
    }

    /// Follows `player` and `settings` from now on, loading as the key changes (and once now).
    func follow(player: PlayerController, settings: AppSettings) {
        tracker?.cancel()
        tracker = ChangeTracker.track({ [weak player] in
            Self.key(player: player, settings: settings)
        }) { [weak self, weak player] _ in
            guard let self, let player else { return }
            self.update(song: player.currentSong, playerDuration: player.duration,
                        settings: settings, sources: player.sources, recording: Self.recordingCode(player))
        }
    }

    func stopFollowing() {
        tracker?.cancel()
        tracker = nil
    }

    static func key(player: PlayerController?, settings: AppSettings) -> Key {
        var key = key(song: player?.currentSong, playerDuration: player?.duration ?? 0, settings: settings)
        key.fileURL = player?.engine.currentItem?.fileURL
        key.recording = player.flatMap(recordingCode)
        return key
    }

    private static func recordingCode(_ player: PlayerController) -> String? {
        guard let item = player.engine.currentItem, item.trackID == player.currentSong?.videoId else { return nil }
        return player.engine.currentRecordingCode ?? ResolvedStream.recordingCode(item.localISRC)
    }

    static func key(song: Song?, playerDuration: TimeInterval, settings: AppSettings) -> Key {
        Key(
            videoId: song?.videoId,
            playerDurationMs: playerDuration > 0 ? Int(playerDuration * 1_000) : 0,
            syncedLyrics: settings.syncedLyrics,
            lyricsSources: settings.lyricsSourceOrder.filter(settings.lyricsSources.contains).map(\.rawValue),
            prioritizeSyllableSync: settings.prioritizeSyllableSync,
            betterLyricsExpiry: BetterLyricsConnection.shared.expiresAt
        )
    }

    /// Restored rows can still name the previous app container. For a stale file reference,
    /// use the same ID-based library lookup as playback, including while the queue is paused.
    static func track(for song: Song, playerDuration: TimeInterval, sources: PlaybackSourceFactory?, recording: String? = nil) -> LyricsTrack {
        var file = PlaybackSourceFactory.localFileURL(of: song)
        if file == nil, song.localPath != nil || song.localUri?.hasPrefix("file://") == true {
            file = sources?.savedFile(song)?.url
        }
        return LyricsTrack(videoId: song.videoId, title: song.title, artist: song.artist, album: song.albumName,
                           durationMs: playerDuration > 0 ? Int(playerDuration * 1_000) : song.durationMillis,
                           isrc: recording, localFileURL: file)
    }

    /// Android's `MainViewModel.loadLyrics` call site: the player's length, and the catalogue's
    /// where it has none yet (a paused track the engine never finished preparing reports no
    /// duration at all, and a lookup that waited for one would wait for ever); a downloaded or
    /// imported file is read for its own lyrics first. Loading what is already loaded is a
    /// cheap no-op inside the session.
    func update(song: Song?, playerDuration: TimeInterval, settings: AppSettings,
                sources: PlaybackSourceFactory? = nil, recording: String? = nil) {
        if song?.videoId != trackId {
            // Replacing the session alone leaves its automatic and manual provider tasks running.
            if trackId != nil { session.reset() }
            trackId = song?.videoId
            session = makeSession()
        }
        guard let song else { return }
        session.load(
            Self.track(for: song, playerDuration: playerDuration, sources: sources, recording: recording),
            preferences: LyricsPreferences(settings: settings)
        )
    }
}
