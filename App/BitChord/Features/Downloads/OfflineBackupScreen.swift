// Browses cached audio by song, artist and album, with offline-aware playback of the visible results.

import BitChordCore
import Combine
import Downloads
import NetworkLibrary
import PlaybackQueue
import Sources
import SwiftUI

private typealias CachedRow = OfflineBackup.CachedSong

private enum CacheOrder: CaseIterable {
    case recent, titleAscending, titleDescending, largest

    var title: String {
        switch self {
        case .recent: L10n.sortRecentlyCached
        case .titleAscending: L10n.sortTitleAscending
        case .titleDescending: L10n.sortTitleDescending
        case .largest: L10n.sortLargestFirst
        }
    }

    /// Stable ties keep the folder's existing most-recent-first order.
    func sorted<Item>(_ items: [Item], title: (Item) -> String, bytes: (Item) -> Int64) -> [Item] {
        switch self {
        case .recent: return items
        case .largest: return items.sorted { bytes($0) > bytes($1) }
        case .titleAscending, .titleDescending:
            let direction: ComparisonResult = self == .titleAscending ? .orderedAscending : .orderedDescending
            return items.sorted { title($0).localizedStandardCompare(title($1)) == direction }
        }
    }
}

/// Keep the group identity across cache changes, so a detail page never plays an evicted snapshot.
private enum CacheGroup: Hashable {
    case artist(String)
    case album(String, id: String?)

    var title: String {
        switch self {
        case .artist(let name), .album(let name, _): name
        }
    }

    static func artist(for song: Song) -> Self {
        let name = song.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        return .artist(name.isEmpty ? L10n.unknownArtist : name)
    }

    static func album(for song: Song) -> Self? {
        guard let name = song.albumName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return .album(name, id: song.albumId)
    }

    func contains(_ song: Song) -> Bool {
        switch self {
        case .artist: Self.artist(for: song) == self
        case .album: Self.album(for: song) == self
        }
    }
}

private struct CacheListing {
    struct Group: Identifiable {
        let id: CacheGroup
        let rows: [CachedRow]
        let bytes: Int64
    }

    let groups: [Group]
    let songs: [CachedRow]
    let bytes: Int64

    init(rows: [CachedRow], tab: LocalMusicState.Tab, group: CacheGroup?, query: String, sort: CacheOrder) {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = rows.filter { row in
            (group?.contains(row.song) ?? true) && (term.isEmpty || LocalLibraryListing.matches(row.song, query: term))
        }
        let ordered = sort.sorted(matches, title: { $0.song.title }, bytes: { $0.bytes })
        if tab == .songs {
            groups = []
            songs = ordered
        } else {
            // Preserve first occurrence for recent order. Untagged songs have no album to open.
            var keys: [CacheGroup] = []
            var buckets: [CacheGroup: [CachedRow]] = [:]
            for row in ordered {
                guard let key = tab == .artists ? CacheGroup.artist(for: row.song) : CacheGroup.album(for: row.song) else { continue }
                if buckets[key] == nil { keys.append(key) }
                buckets[key, default: []].append(row)
            }
            let sections = keys.map { key in
                let songs = buckets[key, default: []]
                return Group(id: key, rows: songs, bytes: songs.reduce(0) { $0 + $1.bytes })
            }
            groups = sort.sorted(sections, title: { $0.id.title }, bytes: { $0.bytes })
            songs = groups.flatMap(\.rows)
        }
        bytes = songs.reduce(0) { $0 + $1.bytes }
    }
}

private struct CacheDestination: Hashable {
    let group: CacheGroup
    let query: String
    let sort: CacheOrder
}

struct OfflineBackupScreen: View {
    @State private var destination: CacheDestination?

    var body: some View {
        CachedSongsPage { destination = $0 }
            .navigationDestination(item: $destination) { target in
                CachedSongsPage(target: target)
            }
    }
}

private struct CachedSongsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(PlayerController.self) private var player
    @State private var rows: [CachedRow]?
    @State private var places = OfflineBackup.Places()
    @State private var tab: LocalMusicState.Tab = .songs
    @State private var sort: CacheOrder
    @State private var query: String
    @State private var searching: Bool
    @FocusState private var searchFocused: Bool
    private let group: CacheGroup?
    private let open: ((CacheDestination) -> Void)?

    init(target: CacheDestination? = nil, open: ((CacheDestination) -> Void)? = nil) {
        self.open = open
        group = target?.group
        _sort = State(initialValue: target?.sort ?? .recent)
        _query = State(initialValue: target?.query ?? "")
        _searching = State(initialValue: target?.query.isEmpty == false)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Color.clear.frame(height: 1).id("cacheTop")
                    Section {
                        if let rows {
                            if rows.isEmpty {
                                MessageState(message: DownloadsText.offlineBackupEmpty)
                            } else {
                                contents(CacheListing(rows: rows, tab: tab, group: group, query: query, sort: sort))
                            }
                        } else {
                            ForEach(0..<10, id: \.self) { _ in SongRowSkeleton() }
                        }
                    } header: {
                        if searching {
                            SearchField(text: $query, prompt: L10n.searchThisFolder, focus: $searchFocused)
                                .padding(.horizontal, AppTheme.gutter)
                                .padding(.vertical, 8)
                                .background(Color(.systemBackground))
                                .onAppear { if query.isEmpty { searchFocused = true } }
                        }
                    }
                }
            }
            .collectionsListBottomInset()
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: query) { proxy.scrollTo("cacheTop", anchor: .top) }
            .onChange(of: sort) { proxy.scrollTo("cacheTop", anchor: .top) }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .navigationTitle(group?.title ?? DownloadsText.offlineBackup)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    searching.toggle()
                    if !searching {
                        searchFocused = false
                        query = ""
                    }
                } label: {
                    Image(systemName: searching ? AppSymbol.close : AppSymbol.search)
                }
                .accessibilityLabel(searching ? L10n.closeSearch : L10n.searchThisFolder)
                .accessibilityIdentifier("cachedSongs.search")
                Menu {
                    Picker(L10n.sortLibrary, selection: $sort) {
                        ForEach(CacheOrder.allCases, id: \.self) { order in
                            Text(order.title).tag(order)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .accessibilityLabel(L10n.sortLibrary)
                .accessibilityValue(sort.title)
                .accessibilityIdentifier("cachedSongs.sort")
            }
        }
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

    @ViewBuilder
    private func contents(_ listing: CacheListing) -> some View {
        VStack(spacing: 14) {
            Label(storageSummary(count: listing.songs.count, bytes: listing.bytes), systemImage: "internaldrive")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            if group == nil {
                PillSegmentedControl(options: LocalMusicState.Tab.allCases.map {
                    PillSegmentedOption(value: $0, title: $0.title, accessibilityIdentifier: "cachedSongs.tab.\($0)")
                }, selection: tab) { selected in
                    if selected != tab { Haptics.shared.play(.select) }
                    tab = selected
                }
                .frame(maxWidth: 480)
            }
            if !listing.songs.isEmpty {
                HStack(spacing: 12) {
                    PlayPill(expanded: true, size: 46) { play(listing.songs) }
                    DetailSecondaryPill(symbol: AppSymbol.shuffle, label: L10n.shuffle, size: 46, identifier: "cachedSongs.shuffle") {
                        play(listing.songs, shuffle: true)
                    }
                }
                .frame(maxWidth: 420)
            }
        }
        .padding(.horizontal, AppTheme.gutter)
        .padding(.vertical, 16)

        if listing.songs.isEmpty {
            MessageState(message: query.isEmpty ? (tab == .albums ? L10n.noAlbumMetadata : DownloadsText.offlineBackupEmpty)
                                 : L10n.nothingMatches(query))
        } else if tab == .songs {
            ForEach(listing.songs) { row in
                CollectionsSongRow(song: row.song, cacheDetail: (summary(for: row), !row.isComplete)) {
                    play(listing.songs, startingAt: row)
                } onMore: {
                    model.router.present(.songActions(row.song))
                }
                if row.id != listing.songs.last?.id { RowDivider(color: Color(.separator).opacity(0.5)) }
            }
        } else {
            ForEach(listing.groups) { section in
                groupRow(section)
                if section.id != listing.groups.last?.id { RowDivider(color: Color(.separator).opacity(0.5)) }
            }
        }
    }

    private func groupRow(_ section: CacheListing.Group) -> some View {
        Button {
            searchFocused = false
            open?(CacheDestination(group: section.id, query: query, sort: sort))
        } label: {
            HStack(spacing: 14) {
                LocalArtwork(song: section.rows.first?.song, cornerRadius: tab == .artists ? 25 : AppTheme.artCorner,
                             placeholderSymbol: tab.symbol)
                    .frame(width: 50, height: 50)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(section.id.title).font(.callout.weight(.semibold)).lineLimit(1)
                    if tab == .albums, let artist = section.rows.first?.song.artist, !artist.isEmpty {
                        Text(artist).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text(storageSummary(count: section.rows.count, bytes: section.bytes))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: AppSymbol.chevronRight)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, AppTheme.gutter)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("cachedSongs.group")
    }

    private func storageSummary(count: Int, bytes: Int64) -> String {
        L10n.songCountPlural(count) + " · " + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func play(_ rows: [CachedRow], startingAt row: CachedRow? = nil, shuffle: Bool = false) {
        let playable = model.network.status.isOnline ? rows : rows.filter(\.isComplete)
        guard let target = row ?? playable.first, let index = playable.firstIndex(where: { $0.id == target.id }) else {
            player.notice = QueueNotice(message: L10n.cachedSongNeedsConnection, symbol: "wifi.slash")
            return
        }
        let source = QueueSource(title: group?.title ?? DownloadsText.offlineBackup, type: .browse, id: LocalBrowseID.offlineBackup)
        let songs = playable.map(\.song)
        if shuffle {
            player.shufflePlay(songs, source: source)
        } else {
            player.play(songs, startAt: index, source: source)
        }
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
