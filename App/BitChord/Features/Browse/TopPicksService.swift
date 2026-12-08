// Builds Home's "Top Picks for You" portrait picks from listener taste, caches results hourly, and resolves station queues on tap.

import BitChordCore
import Canvas
import Foundation
import InnerTube
import os
import Replay

private let topPicksLog = Logger(subsystem: "com.music.bitchord", category: "TopPicks")

/// Metadata driving Home's animated `REPLAY'26` header pill.
struct ReplayYearBadge: Equatable, Sendable {
    let year: Int
    let artworkUrl: String?
    let contentDescription: String
}

/// Curates and resolves personalized Top Picks cards and Mood station queues (ports `TopPicks.kt`).
@MainActor
@Observable
final class TopPicksModel {
    private(set) var picks: [TopPick]?
    private(set) var loading = false

    private var loadedListener: String??
    private var loadedSlot: String?
    private var buildTask: Task<Void, Never>?

    private static let artistsToFetch = 3
    private static let artistPoolSize = 10
    private static let minFilteredQueue = 12
    private static let seedPoolSize = 40
    private static let seedRadioCount = 3
    private static let stationFromMix = 30
    private static let stationTargetSize = 60
    private static let moodPlaylistSample = 3
    private static let moodQueueSize = 60
    private static let photoConcurrency = 4

    /// Stored hourly snapshot on disk so subsequent opens paint `Top Picks for You` without waiting.
    private struct Stored: Codable {
        let listener: String?
        let slot: String
        let picks: [TopPick]
        let photos: [String: String]
    }

    /// Loads or refreshes picks for `listener` once home shelves or local taste are available.
    func loadIfNeeded(
        catalog: BrowseCatalog,
        homeShelves: [HomeShelf],
        listener: String?,
        signedIn: Bool,
        stats: ReplayListeningStats
    ) {
        let slot = Self.hourSlot(Date())
        if loadedListener == .some(listener), loadedSlot == slot, picks != nil {
            return
        }

        if let stored = readDiskSnapshot(),
           stored.listener == listener,
           stored.slot == slot,
           !stored.picks.isEmpty {
            picks = stored.picks
            loadedListener = .some(listener)
            loadedSlot = slot
            let seedPhotos = stored.photos
            Task { await AppleArtistPhotos.shared.seed(seedPhotos) }
            return
        }

        let summary = stats.summary(for: .thisYear)
        let localTaste = Self.localTaste(from: summary)
        // Avoid firing guest `/browse` calls in unit test environments when there is no session or local taste.
        guard signedIn || !localTaste.artists.isEmpty || !localTaste.songs.isEmpty else {
            return
        }

        loadedListener = .some(listener)
        loadedSlot = slot
        buildTask?.cancel()
        loading = true

        buildTask = Task { [weak self] in
            defer { self?.loading = false }
            let built = await Self.buildPicks(
                catalog: catalog,
                homeShelves: homeShelves,
                signedIn: signedIn,
                localTaste: localTaste
            )
            guard !Task.isCancelled, let self else { return }
            if !built.isEmpty {
                self.picks = built
                let photoSnapshot = await AppleArtistPhotos.shared.snapshot()
                self.writeDiskSnapshot(Stored(listener: listener, slot: slot, picks: built, photos: photoSnapshot))
            } else if self.picks == nil {
                self.picks = []
            }
        }
    }

    /// Invalidates cached picks for the current session so pull-to-refresh rebuilds them.
    func resetForRefresh() {
        buildTask?.cancel()
        loadedSlot = nil
        picks = nil
    }

    /// Builds the watch queue behind a station, mood, or artist Top Pick card when tapped.
    static func stationQueue(
        for pick: TopPick,
        catalog: BrowseCatalog,
        signedIn: Bool
    ) async -> [Song] {
        do {
            if pick.kind == .mood {
                return try await moodQueue(for: pick, catalog: catalog)
            }
            guard let target = pick.watch else { return [] }
            if pick.kind == .personalStation || pick.kind == .discoveryStation {
                return try await freshStation(for: pick, target: target, catalog: catalog, signedIn: signedIn)
            }
            return try await catalog.watchQueue(target)
        } catch {
            if !(error is CancellationError) {
                topPicksLog.error("Failed building station queue for \(pick.kind.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
            return []
        }
    }

    /// Creates a station descriptor for a "Find Your Mood" tile or activity card.
    static func moodStation(for mood: TopPickMood) -> TopPick {
        TopPick(kind: .mood, mood: mood, hints: regionHints())
    }

    // MARK: - Card assembly

    private struct LocalTaste {
        let artists: [(name: String, browseId: String?)]
        let songs: [Song]
        let genres: [String]
    }

    private struct ArtistEntry {
        let name: String
        let browseId: String
        let page: ArtistPage

        var relatedArtists: [(name: String, browseId: String)] {
            let own = AppleArtistCatalogue.matchKey(name)
            var seen = Set<String>()
            var result: [(name: String, browseId: String)] = []
            let artistsShelf = page.sections.first { shelf in
                !shelf.items.isEmpty && shelf.items.allSatisfy { $0.browseId?.hasPrefix("UC") == true }
            }
            for item in artistsShelf?.items ?? [] {
                guard let id = item.browseId, id != browseId else { continue }
                let key = AppleArtistCatalogue.matchKey(item.title)
                guard !key.isEmpty, key != own, seen.insert(key).inserted else { continue }
                result.append((item.title, id))
                if result.count >= 4 { break }
            }
            return result
        }
    }

    private enum MixKind: Hashable { case supermix, discover, newRelease }

    private static func localTaste(from summary: ReplaySummary) -> LocalTaste {
        LocalTaste(
            artists: summary.artists.map { ($0.title, $0.browseId) },
            songs: summary.songs.map(\.song),
            genres: summary.genres.map(\.title)
        )
    }

    private static func buildPicks(
        catalog: BrowseCatalog,
        homeShelves: [HomeShelf],
        signedIn: Bool,
        localTaste: LocalTaste
    ) async -> [TopPick] {
        async let historyTask: [Song] = signedIn ? catalog.recentHistory() : []
        async let mixesTask: [MixKind: ShelfItem] = findMixes(homeShelves: homeShelves, signedIn: signedIn, catalog: catalog)

        let history = await historyTask
        let rankedArtists = weightedSample(
            rankArtists(history: history, local: localTaste.artists),
            limit: artistPoolSize,
            count: artistsToFetch
        )

        var artistEntries: [ArtistEntry] = []
        await withTaskGroup(of: (Int, ArtistEntry?).self) { group in
            for (idx, ref) in rankedArtists.enumerated() {
                group.addTask {
                    do {
                        let page = try await catalog.artistLanding(browseId: ref.browseId)
                        let displayName = (page.name?.isEmpty == false ? page.name : nil) ?? ref.name
                        return (idx, ArtistEntry(name: displayName, browseId: ref.browseId, page: page))
                    } catch {
                        if !(error is CancellationError) {
                            topPicksLog.debug("Artist landing skipped for \(ref.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                        }
                        return (idx, nil)
                    }
                }
            }
            var pairs: [(Int, ArtistEntry)] = []
            for await (idx, entry) in group {
                if let entry { pairs.append((idx, entry)) }
            }
            var seenNames = Set<String>()
            for (_, entry) in pairs.sorted(by: { $0.0 < $1.0 }) {
                let key = AppleArtistCatalogue.matchKey(entry.name)
                if seenNames.insert(key).inserted {
                    artistEntries.append(entry)
                }
            }
        }

        let photos = await resolveArtistPhotos(for: artistEntries, catalog: catalog)
        let mixes = await mixesTask

        let lead = latestRelease(from: artistEntries)
        var rest: [TopPick] = []

        if let station = personalStation(mixes: mixes, history: history, local: localTaste) {
            rest.append(station)
        }
        rest.append(moodPick(local: localTaste))
        if let firstArtist = artistEntries.first,
           let pick = andSimilar(artist: firstArtist, photos: photos) {
            rest.append(pick)
        }
        if artistEntries.count > 1,
           let pick = featuredArtist(artist: artistEntries[1], photos: photos) {
            rest.append(pick)
        }
        if let newMix = mixes[.newRelease], let watch = watchTarget(from: newMix) {
            rest.append(
                TopPick(
                    kind: .newReleaseMix,
                    title: newMix.title,
                    subtitle: newMix.subtitle,
                    images: newMix.thumbnailUrl.map { [$0] } ?? [],
                    watch: watch
                )
            )
        }
        if artistEntries.count > 2,
           let pick = andSimilar(artist: artistEntries[2], photos: photos) {
            rest.append(pick)
        }
        if let discovery = discoveryStation(mixes: mixes, artists: artistEntries, history: history) {
            rest.append(discovery)
        }

        return (lead.map { [$0] } ?? []) + rest.shuffled()
    }

    private static func resolveArtistPhotos(for entries: [ArtistEntry], catalog: BrowseCatalog) async -> [String: String] {
        var requests: [(name: String, channel: String?)] = []
        var seen = Set<String>()
        for entry in entries {
            if seen.insert(entry.name).inserted {
                requests.append((entry.name, entry.browseId))
            }
        }
        for entry in entries {
            for rel in entry.relatedArtists {
                if seen.insert(rel.name).inserted {
                    requests.append((rel.name, rel.browseId))
                }
            }
        }

        let byName = Dictionary(uniqueKeysWithValues: entries.map { ($0.name, $0.page) })
        var results: [String: String] = [:]
        await withTaskGroup(of: (String, String?).self) { group in
            var index = 0
            func enqueue() {
                guard index < requests.count else { return }
                let req = requests[index]
                index += 1
                group.addTask {
                    let photo = await AppleArtistPhotos.shared.photo(for: req.name) {
                        if let cached = byName[req.name] {
                            return AppleArtistCatalogue.titles(of: cached)
                        }
                        guard let channel = req.channel else { return [] }
                        do {
                            let page = try await catalog.artistLanding(browseId: channel)
                            return AppleArtistCatalogue.titles(of: page)
                        } catch {
                            return []
                        }
                    }
                    return (req.name, photo)
                }
            }
            for _ in 0..<photoConcurrency { enqueue() }
            while let (name, url) = await group.next() {
                if let url { results[name] = url }
                enqueue()
            }
        }
        return results
    }

    private static func latestRelease(from entries: [ArtistEntry]) -> TopPick? {
        struct Candidate {
            let rank: Int
            let artistName: String
            let item: ShelfItem
            let year: Int
            let isSingle: Bool
        }
        var candidates: [Candidate] = []
        for (rank, entry) in entries.enumerated() {
            for shelf in entry.page.sections {
                guard let first = shelf.items.first,
                      let id = first.browseId,
                      id.hasPrefix("MPRE")
                else {
                    continue
                }
                candidates.append(
                    Candidate(
                        rank: rank,
                        artistName: entry.name,
                        item: first,
                        year: yearOf(first.subtitle),
                        isSingle: first.subtitle.range(of: #"\b(Single|EP)\b"#, options: .regularExpression) != nil
                    )
                )
            }
        }
        guard let best = candidates.max(by: { lhs, rhs in
            if lhs.year != rhs.year { return lhs.year < rhs.year }
            if lhs.isSingle != rhs.isSingle { return !lhs.isSingle && rhs.isSingle }
            return lhs.rank > rhs.rank
        }) else {
            return nil
        }
        return TopPick(
            kind: .latestRelease,
            title: best.item.title,
            subtitle: best.item.subtitle,
            artistName: best.artistName,
            images: best.item.thumbnailUrl.map { [$0] } ?? [],
            browseId: best.item.browseId
        )
    }

    private static func personalStation(mixes: [MixKind: ShelfItem], history: [Song], local: LocalTaste) -> TopPick? {
        if let mix = mixes[.supermix], let watch = watchTarget(from: mix) {
            return TopPick(kind: .personalStation, watch: watch)
        }
        guard let seed = local.songs.first ?? history.first else { return nil }
        return TopPick(
            kind: .personalStation,
            watch: WatchTarget(playlistId: "RDAMVM\(seed.videoId)", videoId: seed.videoId)
        )
    }

    private static func moodPick(local: LocalTaste) -> TopPick {
        let hints = Array(Set(local.genres.map { $0.lowercased() } + regionHints()))
        return TopPick(kind: .mood, mood: moodFor(Date()), hints: hints)
    }

    private static func andSimilar(artist: ArtistEntry, photos: [String: String]) -> TopPick? {
        guard let radio = artist.page.radio,
              let face = photos[artist.name]
        else {
            return nil
        }
        var seen = Set<String>([face])
        let related = artist.relatedArtists.compactMap { rel -> String? in
            guard let photo = photos[rel.name], seen.insert(photo).inserted else { return nil }
            return photo
        }.prefix(2)
        return TopPick(
            kind: .artistAndSimilar,
            title: artist.name,
            artistName: artist.name,
            artistBrowseId: artist.browseId,
            images: [face] + related,
            watch: radio
        )
    }

    private static func featuredArtist(artist: ArtistEntry, photos: [String: String]) -> TopPick? {
        guard let watch = artist.page.shuffle ?? artist.page.radio,
              let face = photos[artist.name]
        else {
            return nil
        }
        return TopPick(
            kind: .featuredArtist,
            title: artist.name,
            subtitle: artist.page.monthlyListenerCount ?? artist.page.subscriberCountText ?? "",
            artistName: artist.name,
            artistBrowseId: artist.browseId,
            images: [face],
            watch: watch
        )
    }

    private static func discoveryStation(
        mixes: [MixKind: ShelfItem],
        artists: [ArtistEntry],
        history: [Song]
    ) -> TopPick? {
        if let mix = mixes[.discover], let watch = watchTarget(from: mix) {
            return TopPick(kind: .discoveryStation, watch: watch)
        }
        guard let seed = artists.first, let radio = seed.page.radio else { return nil }
        return TopPick(
            kind: .discoveryStation,
            artistName: seed.name,
            watch: radio,
            exclude: history.prefix(200).map(\.videoId)
        )
    }

    // MARK: - Queues

    private static func freshStation(
        for pick: TopPick,
        target: WatchTarget,
        catalog: BrowseCatalog,
        signedIn: Bool
    ) async throws -> [Song] {
        async let mixTask = catalog.watchQueue(target)
        async let historyTask: [Song] = signedIn ? catalog.recentHistory() : []

        let history = await historyTask
        let seeds = Array(history.prefix(seedPoolSize).shuffled().prefix(seedRadioCount))
        let extraSongs = await withTaskGroup(of: [Song].self) { group -> [Song] in
            for seed in seeds {
                group.addTask {
                    do {
                        return try await catalog.watchQueue(WatchTarget(playlistId: "RDAMVM\(seed.videoId)", videoId: seed.videoId))
                    } catch {
                        return []
                    }
                }
            }
            var combined: [Song] = []
            for await batch in group { combined.append(contentsOf: batch) }
            return combined
        }

        let mix: [Song]
        do {
            mix = try await mixTask
        } catch {
            if seeds.isEmpty { throw error }
            mix = []
        }

        let discovery = pick.kind == .discoveryStation
        let heard: Set<String> = discovery ? Set(history.map(\.videoId) + pick.exclude) : []
        let seedArtist = discovery ? pick.artistName?.lowercased() : nil

        func keep(_ song: Song) -> Bool {
            if heard.contains(song.videoId) { return false }
            if let seedArtist, !seedArtist.isEmpty, song.artist.lowercased().contains(seedArtist) {
                return false
            }
            return true
        }

        let core = Array(mix.filter(keep).shuffled().prefix(stationFromMix))
        let coreIds = Set(core.map(\.videoId))
        let extra = distinctByVideoId(extraSongs.filter { keep($0) && !coreIds.contains($0.videoId) })
            .shuffled()
            .prefix(max(0, stationTargetSize - core.count))
        let station = (core + extra).shuffled()
        if station.count >= minFilteredQueue { return station }
        return mix.shuffled()
    }

    private static func moodQueue(for pick: TopPick, catalog: BrowseCatalog) async throws -> [Song] {
        guard let mood = pick.mood else { return [] }
        let shelves = try await catalog.moodGenreShelves(browseId: TopPickMood.categoryBrowseId, params: mood.params)
        func playlists(in shelf: HomeShelf) -> [ShelfItem] {
            shelf.items.filter { $0.browseId?.hasPrefix("VL") == true }
        }
        let candidates = shelves.filter { !playlists(in: $0).isEmpty }
        func score(_ shelf: HomeShelf) -> Int {
            let lower = shelf.title.lowercased()
            let wordScore = 2 * mood.shelfWords.filter { lower.contains($0) }.count
            let hintScore = pick.hints.filter { !$0.isEmpty && lower.contains($0) }.count
            return wordScore + hintScore
        }
        guard let bestScore = candidates.map(score).max(),
              let chosenShelf = candidates.filter({ score($0) == bestScore }).randomElement()
        else {
            return []
        }
        let selected = Array(playlists(in: chosenShelf).prefix(6).shuffled().prefix(moodPlaylistSample))
        let songs = await withTaskGroup(of: [Song].self) { group -> [Song] in
            for item in selected {
                guard let browseId = item.browseId else { continue }
                group.addTask {
                    let playlistId = stripVLPrefix(browseId)
                    do {
                        let audio = try await catalog.playlistAsAudio(playlistId: playlistId)
                        if !audio.isEmpty { return audio }
                    } catch {
                        // Fall back cleanly to browseSongs below.
                    }
                    do {
                        return try await catalog.browseSongs(browseId: browseId).songs
                    } catch {
                        return []
                    }
                }
            }
            var all: [Song] = []
            for await batch in group { all.append(contentsOf: batch) }
            return all
        }
        return Array(distinctByVideoId(songs).shuffled().prefix(moodQueueSize))
    }

    // MARK: - Helpers

    private static func rankArtists(history: [Song], local: [(name: String, browseId: String?)]) -> [(name: String, browseId: String)] {
        var scores: [String: (name: String, score: Double)] = [:]
        func credit(id: String?, name: String, weight: Double) {
            guard let id, id.hasPrefix("UC"), !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            if name.caseInsensitiveCompare("Various Artists") == .orderedSame { return }
            let existing = scores[id]
            scores[id] = (existing?.name ?? name, (existing?.score ?? 0) + weight)
        }
        let total = max(history.count, 1)
        for (index, song) in history.enumerated() {
            let recency = 1.0 - Double(index) / Double(total)
            credit(id: song.artistId, name: song.artist, weight: 1.0 + recency * 0.5)
        }
        for (index, artist) in local.enumerated() {
            credit(id: artist.browseId, name: artist.name, weight: Double(local.count - index) * 0.5)
        }
        return scores
            .sorted { $0.value.score > $1.value.score }
            .map { (name: $0.value.name, browseId: $0.key) }
    }

    private static func weightedSample<T>(_ ranked: [T], limit: Int, count: Int) -> [T] {
        var pool = Array(ranked.prefix(limit).enumerated())
        var chosen: [T] = []
        while chosen.count < count, !pool.isEmpty {
            let weights = pool.map { Double(min(ranked.count, limit) - $0.offset) }
            let total = weights.reduce(0, +)
            var roll = Double.random(in: 0..<max(total, 1))
            var pickIndex = 0
            for (i, w) in weights.enumerated() {
                roll -= w
                if roll <= 0 {
                    pickIndex = i
                    break
                }
            }
            chosen.append(pool.remove(at: pickIndex).element)
        }
        return chosen
    }

    private static func findMixes(
        homeShelves: [HomeShelf],
        signedIn: Bool,
        catalog: BrowseCatalog
    ) async -> [MixKind: ShelfItem] {
        func isMix(_ item: ShelfItem) -> Bool {
            guard let id = item.browseId else { return false }
            return stripVLPrefix(id).hasPrefix("RDTMAK")
        }
        var mixItems = homeShelves.flatMap(\.items).filter(isMix)
        if mixItems.isEmpty, signedIn {
            do {
                mixItems = try await catalog.mixedForYou().filter(isMix)
            } catch {
                if !(error is CancellationError) {
                    topPicksLog.debug("mixedForYou lookup failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        guard !mixItems.isEmpty else { return [:] }
        var found: [MixKind: ShelfItem] = [:]
        for item in mixItems {
            let lower = item.title.lowercased()
            let kind: MixKind?
            if lower.contains("supermix") {
                kind = .supermix
            } else if lower.contains("discover") {
                kind = .discover
            } else if lower.contains("new release") {
                kind = .newRelease
            } else {
                kind = nil
            }
            if let kind, found[kind] == nil {
                found[kind] = item
            }
        }
        if found.isEmpty, let first = mixItems.first {
            found[.supermix] = first
        }
        return found
    }

    private static func watchTarget(from item: ShelfItem) -> WatchTarget? {
        guard let rawId = item.browseId else { return nil }
        let browseId = stripVLPrefix(rawId)
        guard !browseId.isEmpty else { return nil }
        return WatchTarget(playlistId: browseId)
    }

    private nonisolated static func stripVLPrefix(_ id: String) -> String {
        id.hasPrefix("VL") ? String(id.dropFirst(2)) : id
    }

    private static func distinctByVideoId(_ songs: [Song]) -> [Song] {
        var seen = Set<String>()
        var out: [Song] = []
        out.reserveCapacity(songs.count)
        for song in songs where seen.insert(song.videoId).inserted {
            out.append(song)
        }
        return out
    }

    private static func moodFor(_ date: Date) -> TopPickMood {
        let hour = Calendar.current.component(.hour, from: date)
        let suited: [TopPickMood]
        switch hour {
        case 5...8: suited = [.energy, .feelGood, .focus]
        case 9...11: suited = [.focus, .feelGood, .energy]
        case 12...16: suited = [.feelGood, .focus, .energy, .relax]
        case 17...19: suited = [.energy, .feelGood, .relax]
        case 20...22: suited = [.love, .relax, .heartbreak, .feelGood]
        default: suited = [.relax, .feelingBlue, .heartbreak, .love]
        }
        if Double.random(in: 0..<1) < 0.7, let picked = suited.randomElement() {
            return picked
        }
        return TopPickMood.coreMoods.randomElement() ?? .feelGood
    }

    static func regionHints() -> [String] {
        switch Locale.current.region?.identifier.uppercased() {
        case "IN": return ["bollywood", "indian", "hindi", "punjabi", "desi"]
        case "PK": return ["pakistani", "urdu", "punjabi"]
        case "KR": return ["k-pop", "korean"]
        case "JP": return ["j-pop", "japanese"]
        case "BR": return ["brazil", "sertanejo", "funk"]
        case "MX", "ES", "AR", "CO", "CL", "PE": return ["latin", "latino", "reggaeton"]
        default: return []
        }
    }

    private static func yearOf(_ subtitle: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: #"\b(19|20)\d{2}\b"#) else { return 0 }
        let matches = regex.matches(in: subtitle, range: NSRange(subtitle.startIndex..<subtitle.endIndex, in: subtitle))
        guard let last = matches.last, let range = Range(last.range, in: subtitle) else { return 0 }
        return Int(subtitle[range]) ?? 0
    }

    private static func hourSlot(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH"
        return formatter.string(from: date)
    }

    private static func snapshotFileURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("top_picks.json", isDirectory: false)
    }

    private func readDiskSnapshot() -> Stored? {
        guard let url = Self.snapshotFileURL(),
              FileManager.default.fileExists(atPath: url.path)
        else {
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(Stored.self, from: data)
        } catch {
            topPicksLog.debug("Could not decode cached Top Picks: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func writeDiskSnapshot(_ stored: Stored) {
        guard let url = Self.snapshotFileURL() else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(stored)
            try data.write(to: url, options: .atomic)
        } catch {
            topPicksLog.debug("Could not persist Top Picks: \(error.localizedDescription, privacy: .public)")
        }
    }
}
