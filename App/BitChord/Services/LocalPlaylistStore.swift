// Persists imported Spotify playlists locally when signed out of YouTube Music or offline.

import BitChordCore
import Foundation
import Observation
import os

private let localPlaylistLog = Logger(subsystem: "com.music.bitchord", category: "LocalPlaylistStore")

/// Locally saved playlist created from an import flow (ports `LocalPlaylistStore.kt`).
@MainActor
@Observable
final class LocalPlaylistStore {
    struct LocalPlaylist: Codable, Hashable, Identifiable, Sendable {
        let id: String
        var title: String
        var thumbnailUrl: String?
        var songs: [Song]

        var browseId: String { LocalBrowseID.playlistPrefix + id }
    }

    private(set) var playlists: [LocalPlaylist] = []
    @ObservationIgnored private let storageURL: URL

    init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.storageURL = appSupport.appendingPathComponent("BitChord", isDirectory: true)
                .appendingPathComponent("local_playlists.json")
        }
        load()
    }

    @discardableResult
    func savePlaylist(title: String, thumbnailUrl: String?, songs: [Song]) -> LocalPlaylist {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = "sp_local_\(Int(Date().timeIntervalSince1970 * 1000))"
        let playlist = LocalPlaylist(
            id: id,
            title: trimmed.isEmpty ? L10n.newPlaylist : trimmed,
            thumbnailUrl: thumbnailUrl ?? songs.first?.thumbnailUrl,
            songs: songs
        )
        playlists = [playlist] + playlists.filter { $0.id != id }
        persist()
        return playlist
    }

    func deletePlaylist(_ idOrBrowseId: String) {
        let cleanId = stripPrefix(idOrBrowseId)
        let next = playlists.filter { $0.id != cleanId && $0.id != idOrBrowseId && $0.browseId != idOrBrowseId }
        guard next.count != playlists.count else { return }
        playlists = next
        persist()
    }

    func renamePlaylist(_ idOrBrowseId: String, to newTitle: String) {
        let cleanTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let cleanId = stripPrefix(idOrBrowseId)
        playlists = playlists.map { playlist in
            guard playlist.id == cleanId || playlist.id == idOrBrowseId || playlist.browseId == idOrBrowseId else {
                return playlist
            }
            var updated = playlist
            updated.title = cleanTitle
            return updated
        }
        persist()
    }

    func removeSong(from browseId: String, song: Song) {
        playlists = playlists.map { playlist in
            guard playlist.browseId == browseId else { return playlist }
            guard let firstIndex = playlist.songs.firstIndex(where: { $0.videoId == song.videoId }) else {
                return playlist
            }
            var updated = playlist
            updated.songs.remove(at: firstIndex)
            return updated
        }
        persist()
    }

    func playlist(for idOrBrowseId: String) -> LocalPlaylist? {
        let cleanId = stripPrefix(idOrBrowseId)
        return playlists.first { $0.id == cleanId || $0.id == idOrBrowseId || $0.browseId == idOrBrowseId }
    }

    private func stripPrefix(_ id: String) -> String {
        var result = id
        if result.hasPrefix(LocalBrowseID.playlistPrefix) {
            result = String(result.dropFirst(LocalBrowseID.playlistPrefix.count))
        }
        if result.hasPrefix("VL") {
            result = String(result.dropFirst(2))
        }
        return result
    }

    private func load() {
        do {
            guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
            let data = try Data(contentsOf: storageURL)
            playlists = try JSONDecoder().decode([LocalPlaylist].self, from: data)
        } catch {
            localPlaylistLog.error("Failed to load local playlists: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func persist() {
        do {
            let folder = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(playlists)
            try data.write(to: storageURL, options: [.atomic])
        } catch {
            localPlaylistLog.error("Failed to save local playlists: \(error.localizedDescription, privacy: .public)")
        }
    }
}
