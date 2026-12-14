// Browses cached audio by song, artist and album, with offline-aware playback of the visible results.

import BitChordCore
import Combine
import Downloads
import NetworkLibrary
import PlaybackQueue
import Sources
import SwiftUI

private typealias CachedRow = OfflineBackup.CachedSong

/// The three rounded storage bars on Android's Library row and cache cover.
struct CacheStorageMark: View {
    var body: some View {
        Canvas { context, size in
            let unit = size.width / 20
            var bars = Path()
            for index in 0..<3 {
                let y = CGFloat(index) * 6 * unit
                bars.addRoundedRect(in: CGRect(x: 0, y: y, width: size.width, height: 4 * unit),
                                    cornerSize: CGSize(width: 2 * unit, height: 2 * unit))
                bars.addRect(CGRect(x: 2 * unit, y: y + unit, width: 2 * unit, height: 2 * unit))
            }
            context.fill(bars, with: .foreground, style: FillStyle(eoFill: true))
        }
        .aspectRatio(1.25, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var showNavTitle = false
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
                            contents(CacheListing(rows: rows, tab: tab, group: group, query: query, sort: sort))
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
            .coordinateSpace(name: "cachedSongsScroll")
            .collectionsListBottomInset()
            .onChange(of: searching) { proxy.scrollTo("cacheTop", anchor: .top) }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: query) { proxy.scrollTo("cacheTop", anchor: .top) }
            .onChange(of: sort) { proxy.scrollTo("cacheTop", anchor: .top) }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .navigationTitle(group?.title ?? (showNavTitle || searching ? DownloadsText.offlineBackup : ""))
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
                    Image(systemName: "line.3.horizontal.decrease")
                }
                .accessibilityLabel(L10n.sortLibrary)
                .accessibilityValue(sort.title)
                .accessibilityIdentifier("cachedSongs.sort")
                if !model.router.path(for: model.router.selectedTab).contains(where: \.isSettingsOrAccount) {
                    TopBarAccountButton()
                }
            }
        }
        // A successful download moves its row out of this folder even when the cache stays unchanged.
        .task(id: model.downloadLibrary.saved) {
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
        let songs = listing.songs.map(\.song)
        let metadata = [L10n.trackCountPlural(songs.count), songs.playtime,
                        ByteCountFormatter.string(fromByteCount: listing.bytes, countStyle: .file)]
            .compactMap { $0 }.joined(separator: " · ")
        VStack(spacing: 0) {
            if group == nil && !searching {
                folderHeader
            }
            if !songs.isEmpty {
                Text(metadata)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 5)
                HStack(spacing: 12) {
                    PlayPill(expanded: true, size: 48) { play(listing.songs) }
                    DetailSecondaryPill(symbol: AppSymbol.shuffle, label: L10n.shuffle, size: 48, identifier: "cachedSongs.shuffle") {
                        play(listing.songs, shuffle: true)
                    }
                    CacheDownloadButton(songs: songs, folder: true)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 12)
                .frame(maxWidth: 480)
                .padding(.top, 16)
            }
            if group == nil, rows?.isEmpty == false {
                PillSegmentedControl(options: LocalMusicState.Tab.allCases.map {
                    PillSegmentedOption(value: $0, title: $0.title, accessibilityIdentifier: "cachedSongs.tab.\($0)")
                }, selection: tab, highContrast: true) { tab = $0 }
                .frame(maxWidth: 480)
                .padding(.top, 16)
            }
        }
        .padding(.horizontal, AppTheme.gutter)
        .padding(.bottom, 12)

        if listing.songs.isEmpty {
            let emptyMessage = tab == .albums && rows?.isEmpty == false ? L10n.noAlbumMetadata : DownloadsText.offlineBackupEmpty
            MessageState(message: query.isEmpty ? emptyMessage : L10n.nothingMatches(query))
        } else if tab == .songs {
            ForEach(listing.songs) { row in
                CachedSongRow(row: row, source: sourceName(for: row)) {
                    play(listing.songs, startingAt: row)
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

    private var folderHeader: some View {
        let dark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(spacing: 0) {
            shape.fill(LinearGradient(colors: dark ? [Color(white: 0.16), Color(white: 0.115)]
                                                   : [Color(white: 0.95), Color(white: 0.88)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay { shape.strokeBorder(.primary.opacity(0.13), lineWidth: 1) }
                .overlay {
                    GeometryReader { proxy in
                        CacheStorageMark()
                            .foregroundStyle(Color(white: dark ? 0.4 : 0.57))
                            .frame(width: proxy.size.width * 0.30)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .containerRelativeFrame(.horizontal) { width, _ in
                    min(width * 0.76, verticalSizeClass == .compact ? 140 : 310)
                }
                .accessibilityHidden(true)
            Text(DownloadsText.offlineBackup)
                .font(CollectionsType.headline)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 18)
                .onGeometryChange(for: Bool.self) { $0.frame(in: .named("cachedSongsScroll")).maxY < 12 } action: {
                    showNavTitle = $0
                }
            Text(DownloadsText.offlineBackupSubtitle)
                .font(.body)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.top, 2)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 6)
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

/// Keep the download and menu targets outside the play gesture.
private struct CachedSongRow: View {
    let row: CachedRow
    let source: String
    let onPlay: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(PlayerController.self) private var player

    var body: some View {
        let song = row.song
        let summary = source + " · " + ByteCountFormatter.string(fromByteCount: row.bytes, countStyle: .file)
        let current = player.currentSong?.isSameTrackAs(song) == true
        HStack(spacing: 0) {
            HStack(spacing: 12) {
                ArtworkImage(song: song, pixels: ArtworkSize.row, cornerRadius: AppTheme.artCorner)
                    .artworkFrame(50, cornerRadius: AppTheme.artCorner)
                    .overlay {
                        if current {
                            ZStack {
                                RoundedRectangle(cornerRadius: AppTheme.artCorner).fill(.black.opacity(0.48))
                                Image(systemName: player.isPlaying ? "waveform" : AppSymbol.play)
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    ExplicitSongTitle(song: song, font: CollectionsType.title, color: .primary)
                    HStack(spacing: 5) {
                        ViewThatFits(in: .horizontal) {
                            Text(song.artist.isEmpty ? summary : song.artist + " · " + summary)
                                .fixedSize(horizontal: true, vertical: false)
                            HStack(spacing: 4) {
                                if !song.artist.isEmpty {
                                    Text(song.artist)
                                    Text("·")
                                }
                                Text(source)
                            }
                        }
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                        if !row.isComplete {
                            Text(L10n.cachedSongPartial)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                                .layoutPriority(1)
                        }
                    }
                    .font(CollectionsType.bodySmall)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let duration = song.durationText, !duration.isEmpty {
                    Text(duration)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 5)
            .heldContextTrigger(squeezeScale: 0.97, onTap: onPlay, onHold: showMenu)
            .modifier(SongRowAccessibility(song: song, isCurrent: current, onTap: onPlay, onMore: showMenu,
                                           detail: row.isComplete ? summary : summary + ", " + L10n.cachedSongPartial))
            .accessibilityAction(named: Text(player.settings.swipeToPlayNext ? L10n.playNext : L10n.addToQueue)) {
                player.queueFromSwipe(song)
            }
            CacheDownloadButton(songs: [song], folder: false)
            MenuAnchorButton(showsPreviewCard: false, action: showMenu) {
                Image(systemName: AppSymbol.more)
                    .font(.system(size: 16, weight: .bold))
                    .rotationEffect(.degrees(90))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.more)
        }
        .padding(.leading, AppTheme.gutter)
        .modifier(SwipeToQueue(enabled: true, playNext: player.settings.swipeToPlayNext) {
            player.queueFromSwipe(song)
        })
    }

    private func showMenu() {
        Haptics.shared.play(.tap)
        model.router.present(.songActions(row.song))
    }
}

/// The folder action and each track use the same queue, including Wi-Fi holds and retry.
private struct CacheDownloadButton: View {
    let songs: [Song]
    let folder: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let active = model.downloads.active
        let busy = songs.allSatisfy { active[$0.videoId]?.isInFlight == true }
        let state = folder ? nil : songs.first.flatMap { active[$0.videoId] }
        let label: String = if busy { L10n.downloading }
            else if folder { L10n.downloadAll }
            else if state == nil { L10n.download }
            else { L10n.retry }
        Button {
            Haptics.shared.play(.tap)
            if busy {
                model.router.present(.downloadManager)
            } else {
                enqueue()
            }
        } label: {
            Group {
                if busy {
                    if case .running(let fraction) = state, fraction > 0 {
                        ProgressView(value: fraction).progressViewStyle(.circular)
                    } else {
                        Image(systemName: "arrow.down.circle.dotted")
                    }
                } else if case .failed = state {
                    Image(systemName: "arrow.clockwise")
                } else {
                    Image(systemName: "arrow.down.to.line")
                }
            }
            .font(.system(size: folder ? 18 : 15, weight: .heavy))
            .foregroundStyle(folder ? Color.primary : Color.secondary)
            .frame(width: folder ? 48 : 44, height: folder ? 48 : 44)
            .background {
                if folder {
                    Circle().fill(colorScheme == .dark ? Color(white: 0.08) : Color(white: 0.95))
                        .overlay { Circle().strokeBorder(.secondary, lineWidth: 0.75) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(folder ? "cachedSongs.downloadAll" : "cachedSongs.download")
    }

    private func enqueue() {
        guard model.network.status.isOnline else {
            model.player.notice = QueueNotice(message: L10n.noInternetConnection, symbol: AppSymbol.offline)
            return
        }
        let tracks = songs.filter {
            !model.downloadLibrary.isDownloaded($0.videoId) && model.downloads.active[$0.videoId]?.isInFlight != true
        }.map { song in
            var track = song
            track.downloadFormat = nil
            track.localDateAddedSeconds = nil
            return track
        }
        guard !tracks.isEmpty else { return }
        CollectionsStore.shared(for: model).enqueueDownloads(tracks, nil)
    }
}
