// Resolves Spotify playlist tracks into playable YouTube Music tracks with bounded concurrency.

import BitChordCore
import Canvas
import Foundation
import InnerTube
import os
import Sources

private let spotifyMatcherLog = Logger(subsystem: "com.music.bitchord", category: "SpotifyMatcher")

/// Identity markers and placeholder helpers for Spotify tracks before YouTube matching finishes.
enum SpotifySongMarker {
    static let pendingPrefix = "sp_pending:"
    static let missingPrefix = "sp_missing:"

    static func isPending(_ song: Song) -> Bool {
        song.videoId.hasPrefix(pendingPrefix)
    }

    static func isMissing(_ song: Song) -> Bool {
        song.videoId.hasPrefix(missingPrefix)
    }

    static func isUnplayable(_ song: Song) -> Bool {
        isPending(song) || isMissing(song)
    }

    static func placeholder(for track: SpotifyTrack, index: Int) -> Song {
        Song(
            videoId: "\(pendingPrefix)\(index):\(track.id)",
            title: track.title,
            artist: track.artist,
            thumbnailUrl: track.thumbnailUrl,
            durationText: track.durationSec.map(formatDuration),
            albumName: track.album,
            isExplicit: track.isExplicit ? true : nil
        )
    }

    static func markMissing(_ placeholder: Song) -> Song {
        guard isPending(placeholder) else { return placeholder }
        var copy = placeholder
        copy.videoId = missingPrefix + placeholder.videoId.dropFirst(pendingPrefix.count)
        return copy
    }

    static func playableSongs(in songs: [Song]) -> [Song] {
        songs.filter { !isUnplayable($0) }
    }

    private static func formatDuration(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

/// Searches YouTube Music and selects the best catalogue match for a Spotify track.
enum SpotifyTrackMatcher {
    static func match(_ track: SpotifyTrack, using repository: YTMusicRepository) async -> Song? {
        let query = "\(track.title) \(track.artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        do {
            let results = try await repository.search(query: query, filter: .songs)
            let candidates: [Song] = results.compactMap { result in
                switch result {
                case .topTrack(let song), .track(let song):
                    return song
                case .browse:
                    return nil
                }
            }
            let target = TrackMatcher.Target(
                track.title,
                track.artist,
                durationSec: track.durationSec,
                album: track.album,
                isExplicit: track.isExplicit ? true : nil
            )
            return TrackMatcher.best(candidates, target) ?? candidates.first
        } catch is CancellationError {
            return nil
        } catch {
            spotifyMatcherLog.debug("Spotify track match failed for '\(track.title, privacy: .public)': \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
