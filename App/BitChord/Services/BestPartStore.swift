// Caches YouTube replay heatmaps and resolves each playing track's Best Part timestamp.
import BitChordCore
import Foundation
import InnerTube
import Lyrics
import OSLog

private let bestPartLog = Logger(subsystem: "com.music.bitchord", category: "BestPart")

/// Fetches, caches, and resolves each song's Best Part timestamp from YouTube heatmaps and synced lyrics.
actor BestPartStore {
    static let shared = BestPartStore()

    private static let cacheFileName = "best_parts.json"
    private static let heatmapTimeout: Duration = .seconds(5)
    private static let hitTtlMs: Int64 = 30 * 24 * 60 * 60 * 1_000
    private static let missTtlMs: Int64 = 7 * 24 * 60 * 60 * 1_000
    private static let maxKeptEntries = 250

    private struct StoredHeat: Codable {
        var segmentMs: Int64
        var intensity: [Float]
        var fetchedAtMs: Int64

        var heatmap: BestPartHeatmap? {
            guard segmentMs > 0, intensity.count >= BestPartAnalyzer.minMarkers else { return nil }
            return BestPartHeatmap(segmentMs: segmentMs, intensity: intensity)
        }
    }

    private struct StoredArchive: Codable {
        var version: Int = 1
        var heats: [String: StoredHeat] = [:]
    }

    private enum HeatmapFetchResult {
        case resolved(BestPartHeatmap?)
        case failed
    }

    private var loaded = false
    private var entries: [String: StoredHeat] = [:]
    private var resolvedStarts: [String: BestPartStart] = [:]
    private var inFlight: [String: Task<HeatmapFetchResult, Never>] = [:]
    private let cacheURL: URL

    init(cacheURL: URL? = nil) {
        if let cacheURL {
            self.cacheURL = cacheURL
        } else {
            self.cacheURL = URL.applicationSupportDirectory
                .appending(path: "BitChord", directoryHint: .isDirectory)
                .appending(path: Self.cacheFileName)
        }
    }

    /// Returns the Best Part start position in milliseconds for `song`, or `nil` if only a fallback exists.
    func bestPartMs(
        for song: Song,
        syncedLines: [LyricLine]?,
        playerDurationSeconds: TimeInterval
    ) async -> Int64? {
        do {
            try Task.checkCancellation()
            await ensureLoaded()
            let heat = try await heatmap(for: song)
            try Task.checkCancellation()
            let songDurationMs = Int64(song.durationMillis)
            let playerDurationMs = playerDurationSeconds.isFinite && playerDurationSeconds > 0
                ? Int64((playerDurationSeconds * 1_000).rounded())
                : 0
            let resolvedDurationMs: Int64
            if songDurationMs > 0 {
                resolvedDurationMs = songDurationMs
            } else if playerDurationMs > 0 {
                resolvedDurationMs = playerDurationMs
            } else {
                resolvedDurationMs = heat?.durationMs ?? 0
            }

            let timedLines = (syncedLines ?? []).compactMap { line -> BestPartTimedLine? in
                guard line.timeMs >= 0 else { return nil }
                return BestPartTimedLine(timeMs: Int64(line.timeMs), text: line.text, isGap: line.isGap)
            }
            let result = BestPartAnalyzer.pick(heat: heat, lines: timedLines, durationMs: resolvedDurationMs)
            DebugLog.d("BestPart", "Resolved \(song.videoId): source=\(result.source.rawValue) startMs=\(result.startMs) heat=\(heat != nil) lines=\(timedLines.count)")
            guard result.source != .fallback else { return nil }
            return result.startMs
        } catch is CancellationError {
            return nil
        } catch {
            bestPartLog.error("Failed resolving Best Part for \(song.videoId, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Returns cached in-memory Best Part start without launching any network call.
    func cachedStart(for videoId: String) -> BestPartStart? {
        resolvedStarts[videoId]
    }

    /// Resolves a song's Best Part start (YouTube heatmap -> synced lyric chorus -> fallback) for Replay stories.
    func startForStory(
        _ song: Song,
        lyrics repository: LyricsRepository,
        preferences: LyricsPreferences,
        localFileURL: URL?
    ) async -> BestPartStart {
        if let cached = resolvedStarts[song.videoId] {
            return cached
        }
        do {
            try Task.checkCancellation()
            await ensureLoaded()
            let heat = try await heatmap(for: song)
            try Task.checkCancellation()
            let songDurationMs = Int64(song.durationMillis)
            let resolvedDurationMs = songDurationMs > 0 ? songDurationMs : (heat?.durationMs ?? 0)

            var timedLines: [BestPartTimedLine] = []
            if preferences.syncedLyricsEnabled && !preferences.activeSources.isEmpty && (localFileURL != nil || resolvedDurationMs > 0) {
                let lyricsResult = await Self.withTimeoutNoThrow(.seconds(5)) {
                    await repository.lyrics(
                        for: LyricsTrack(
                            videoId: song.videoId,
                            title: song.title,
                            artist: song.artist,
                            album: song.albumName,
                            durationMs: Int(resolvedDurationMs),
                            localFileURL: localFileURL
                        ),
                        preferences: preferences
                    )
                }
                if let result = lyricsResult, result.isTimed {
                    timedLines = result.lines.compactMap { line in
                        guard line.timeMs >= 0 else { return nil }
                        return BestPartTimedLine(timeMs: Int64(line.timeMs), text: line.text, isGap: line.isGap)
                    }
                }
            }
            let picked = BestPartAnalyzer.pick(heat: heat, lines: timedLines, durationMs: resolvedDurationMs)
            if picked.source != .fallback {
                resolvedStarts[song.videoId] = picked
            }
            return picked
        } catch is CancellationError {
            return BestPartStart(startMs: BestPartAnalyzer.fallbackMs(durationMs: Int64(song.durationMillis)), source: .fallback)
        } catch {
            bestPartLog.error("Failed resolving story Best Part for \(song.videoId, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return BestPartStart(startMs: BestPartAnalyzer.fallbackMs(durationMs: Int64(song.durationMillis)), source: .fallback)
        }
    }

    private static func withTimeoutNoThrow<T: Sendable>(
        _ duration: Duration,
        operation: @escaping @Sendable () async -> T?
    ) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await operation() }
            group.addTask {
                do {
                    try await Task.sleep(for: duration)
                } catch {
                    return nil
                }
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func heatmap(for song: Song) async throws -> BestPartHeatmap? {
        guard song.localUri == nil, Self.isYouTubeVideoID(song.videoId) else { return nil }
        let id = song.videoId
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)

        if let kept = entries[id] {
            let heat = kept.heatmap
            let ttl = heat != nil ? Self.hitTtlMs : Self.missTtlMs
            if nowMs - kept.fetchedAtMs < ttl {
                return heat
            }
        }

        if let existingTask = inFlight[id] {
            let existingResult = await existingTask.value
            switch existingResult {
            case .resolved(let fetched): return fetched
            case .failed: return entries[id]?.heatmap
            }
        }

        let task = Task<HeatmapFetchResult, Never> { [id] in
            do {
                let response = try await Self.withTimeout(Self.heatmapTimeout) {
                    try await InnerTubeClient.shared.webNext(videoId: id)
                }
                guard let response else {
                    return .failed
                }
                return .resolved(BestPartHeatmap.parse(from: response))
            } catch is CancellationError {
                return .failed
            } catch {
                bestPartLog.debug("Heatmap fetch failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                return .failed
            }
        }
        inFlight[id] = task
        let result = await task.value
        inFlight[id] = nil

        switch result {
        case .resolved(let fetched):
            entries[id] = StoredHeat(
                segmentMs: fetched?.segmentMs ?? 0,
                intensity: fetched?.intensity ?? [],
                fetchedAtMs: nowMs
            )
            await persist()
            return fetched
        case .failed:
            // Keep stale entry when available and avoid poisoning cache with an offline failure.
            return entries[id]?.heatmap
        }
    }

    /// Distinguishes an 11-character YouTube video ID from addon keys and local file URIs.
    static func isYouTubeVideoID(_ videoId: String) -> Bool {
        guard videoId.count == 11 else { return false }
        return videoId.unicodeScalars.allSatisfy { scalar in
            ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "_" || scalar == "-"
        }
    }

    private static func withTimeout<T: Sendable>(
        _ duration: Duration,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T? {
        try await withThrowingTaskGroup(of: T?.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: duration)
                return nil
            }
            let first = try await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func ensureLoaded() async {
        guard !loaded else { return }
        loaded = true
        do {
            guard FileManager.default.fileExists(atPath: cacheURL.path) else { return }
            let data = try Data(contentsOf: cacheURL)
            let archive = try JSONDecoder().decode(StoredArchive.self, from: data)
            entries = archive.heats
        } catch {
            bestPartLog.warning("Discarding unreadable Best Part cache: \(error.localizedDescription, privacy: .public)")
            do {
                try FileManager.default.removeItem(at: cacheURL)
            } catch {
                bestPartLog.debug("Could not delete corrupted Best Part cache: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func persist() async {
        do {
            let folder = cacheURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                var mutableFolder = folder
                try mutableFolder.setResourceValues(values)
            }
            let sorted = entries
                .sorted { $0.value.fetchedAtMs > $1.value.fetchedAtMs }
                .prefix(Self.maxKeptEntries)
            let bounded = Dictionary(uniqueKeysWithValues: sorted.map { ($0.key, $0.value) })
            entries = bounded
            let data = try JSONEncoder().encode(StoredArchive(heats: bounded))
            try data.write(to: cacheURL, options: .atomic)
        } catch {
            bestPartLog.warning("Could not write Best Part cache: \(error.localizedDescription, privacy: .public)")
        }
    }
}
