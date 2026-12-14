// Presents cached songs with their origin, saved audio size and offline availability.

import BitChordCore
import Combine
import NetworkLibrary
import PlaybackQueue
import Sources
import SwiftUI

struct OfflineBackupScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(PlayerController.self) private var player
    @State private var rows: [OfflineBackup.CachedSong]?
    /// Where each row sits for this visit.
    @State private var places = OfflineBackup.Places()

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let rows {
                    if rows.isEmpty {
                        MessageState(message: DownloadsText.offlineBackupEmpty)
                    }
                    ForEach(rows) { row in
                        CollectionsSongRow(song: row.song, cacheDetail: (summary(for: row), !row.isComplete)) {
                            play(row, in: rows)
                        } onMore: {
                            model.router.present(.songActions(row.song))
                        }
                        if row.id != rows.last?.id { RowDivider(color: Color(.separator).opacity(0.5)) }
                    }
                } else {
                    ForEach(0..<10, id: \.self) { _ in SongRowSkeleton() }
                }
            }
        }
        .collectionsListBottomInset()
        .navigationTitle(DownloadsText.offlineBackup)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            for await _ in model.offlineBackup.changes.values {
                let fresh = await model.offlineBackup.cachedSongs()
                guard !Task.isCancelled else { return }
                let byID = Dictionary(fresh.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                rows = OfflineBackup.ordered(fresh.map(\.song), places: &places).compactMap { byID[$0.videoId] }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.offlineBackup")
    }

    private func play(_ row: OfflineBackup.CachedSong, in rows: [OfflineBackup.CachedSong]) {
        let playable = model.network.status.isOnline ? rows : rows.filter(\.isComplete)
        guard let index = playable.firstIndex(where: { $0.id == row.id }) else {
            player.notice = QueueNotice(message: L10n.cachedSongNeedsConnection, symbol: "wifi.slash")
            return
        }
        player.play(playable.map(\.song), startAt: index, source: QueueSource(
            title: DownloadsText.offlineBackup, type: .browse, id: LocalBrowseID.offlineBackup
        ))
    }

    private func summary(for row: OfflineBackup.CachedSong) -> String {
        let size = ByteCountFormatter.string(fromByteCount: row.bytes, countStyle: .file)
        return sourceName(for: row) + " · " + size
    }

    private func sourceName(for row: OfflineBackup.CachedSong) -> String {
        let key = row.source.key
        if SmbConfig.isSmbId(key.trackID) { return L10n.smb }
        if WebDavConfig.isWebDavId(key.trackID) { return L10n.webdav }
        if let source = SourceRegistry.parseTrackKey(row.song.videoId) {
            if let config = model.sourceRegistry.config(source.configId) { return config.displayName }
            return row.source.origin?.sourceKind?.label ?? L10n.unknownSource
        }
        if let origin = row.source.origin {
            if origin == .youtube { return "YouTube" }
            return origin.sourceKind?.label ?? L10n.unknownSource
        }
        // Older indexes only identify YouTube's own variants. An upgrade or substitute
        // key can refer to multiple providers, so its source cannot be inferred.
        switch key.rendition {
        case "opus", "premium", "premium-opus": return "YouTube"
        case nil where key.trackID.utf8.count == 11: return "YouTube"
        default: return L10n.unknownSource
        }
    }
}
