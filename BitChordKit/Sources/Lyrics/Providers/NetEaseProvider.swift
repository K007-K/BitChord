// Looks up optional NetEase lyrics and validates recording identity and timing before display.
import BitChordCore
import Foundation

struct NetEaseProvider: LyricsProvider {
    private let http: LyricsHTTP
    private let base: String?
    private let songID: @MainActor @Sendable (String) -> Int?

    init(session: URLSession, songID: @escaping @MainActor @Sendable (String) -> Int? = { _ in nil }) {
        self.songID = songID
        http = LyricsHTTP(session: session)
        let host = Bundle.main.object(forInfoDictionaryKey: "NETEASE_LYRICS_HOST") as? String
        base = host.flatMap { host in
            guard let url = URLComponents(string: "https://" + host),
                  url.host?.isEmpty == false, url.user == nil, url.password == nil,
                  url.path.isEmpty, url.query == nil, url.fragment == nil else { return nil }
            return url.string
        }
    }

    func lyrics(for request: LyricsProviderRequest) async throws -> LyricsProviderAnswer? {
        var stage = "metadata"
        var code: Int?
        do {
            try Task.checkCancellation()
            guard let base else { throw LyricsProviderFailure.serviceUnavailable }
            guard !request.title.kIsBlank, !request.artist.kIsBlank, request.durationMs > 0 else {
                throw LyricsProviderFailure.missingMetadata
            }
            // All routes share one budget. Resolve the hint lazily so manual retries can
            // use a stream that arrived after playback started without reloading the session.
            let deadline = ProcessInfo.processInfo.systemUptime + LyricsHTTP.standardDeadline
            var recordingID: Int?
            if let hint = await songID(request.videoId), hint > 0 {
                stage = "detail"
                let detail = LyricsURL.make(base + "/api/song/detail", [
                    ("id", String(hint)), ("ids", "[\(hint)]")
                ])
                do {
                    let value = try await response(detail, deadline: deadline)
                    if let songs = value["songs"]?.array,
                       Self.recording(in: songs, for: request) == hint {
                        recordingID = hint
                    }
                    TrackLog.d("Lyrics", "NetEase stage=detail result=\(recordingID == nil ? "unverified" : "matched")", about: request.videoId)
                } catch where Self.canTryAlternate(error) {
                    TrackLog.d("Lyrics", "NetEase stage=detail fallback=search", about: request.videoId)
                }
            }

            if recordingID == nil {
                let query = [
                    ("s", request.title + " " + request.artist), ("type", "1"), ("limit", "10"), ("offset", "0")
                ]
                stage = "search"
                let songs: [LyricsJSON]
                do {
                    let search = LyricsURL.make(base + "/api/search/get/web", query)
                    songs = try Self.searchResults(await response(search, deadline: deadline))
                } catch where Self.canTryAlternate(error) {
                    TrackLog.d("Lyrics", "NetEase stage=search fallback=cloudSearch", about: request.videoId)
                    stage = "cloudSearch"
                    let cloud = LyricsURL.make(base + "/api/cloudsearch/pc", query)
                    songs = try Self.searchResults(await response(cloud, deadline: deadline))
                }
                recordingID = Self.recording(in: songs, for: request)
            }
            guard let id = recordingID else { throw LyricsProviderFailure.noMatch }

            stage = "lyrics"
            let answer: LyricsProviderAnswer?
            do {
                let lyrics = LyricsURL.make(base + "/api/song/lyric", [
                    ("id", String(id)), ("lv", "-1"), ("kv", "-1"), ("yv", "-1")
                ])
                let body = try await response(lyrics, deadline: deadline)
                answer = try Self.answer(body, duration: request.durationMs)
            } catch where Self.canTryAlternate(error) {
                TrackLog.d("Lyrics", "NetEase stage=lyrics fallback=lyricsV1", about: request.videoId)
                stage = "lyricsV1"
                let lyrics = LyricsURL.make(base + "/api/song/lyric/v1", [
                    ("id", String(id)), ("lv", "1"), ("kv", "1"), ("yv", "1"), ("tv", "-1")
                ])
                let body = try await response(lyrics, deadline: deadline)
                answer = try Self.answer(body, duration: request.durationMs)
            }
            try Task.checkCancellation()
            TrackLog.d("Lyrics", "NetEase stage=\(stage) result=\(answer == nil ? "noLyrics" : "found")", about: request.videoId)
            return answer
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            let reason: LyricsProviderFailure
            switch error {
            case let failure as LyricsProviderFailure:
                reason = failure
            case LyricsHTTPError.status(let status):
                code = status
                reason = status == 429 ? .rateLimited : .serviceUnavailable
            case is LyricsDeadlineExceeded:
                code = URLError.timedOut.rawValue
                reason = .timedOut
            case let urlError as URLError:
                code = urlError.errorCode
                switch urlError.code {
                case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
                     .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
                     .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection:
                    reason = .secureConnection
                case .timedOut: reason = .timedOut
                default: reason = .connection
                }
            default:
                reason = .invalidResponse
            }
            let detail = code.map { " code=\($0)" } ?? ""
            TrackLog.d("Lyrics", "NetEase stage=\(stage) result=\(reason.rawValue)\(detail)", about: request.videoId)
            throw reason
        }
    }

    // Only retry incompatible endpoints. Respect TLS errors, throttling and genuine misses.
    private static func canTryAlternate(_ error: Error) -> Bool {
        switch error {
        case LyricsProviderFailure.invalidResponse, LyricsHTTPError.status(404), LyricsHTTPError.status(405): true
        default: false
        }
    }

    private func response(_ url: URL?, deadline: TimeInterval) async throws -> LyricsJSON {
        try Task.checkCancellation()
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { throw LyricsDeadlineExceeded() }
        let body = try await http.getResponse(url, deadline: remaining)
        try Task.checkCancellation()
        guard let root = LyricsJSON.parse(body), let code = root["code"]?.long else {
            throw LyricsProviderFailure.invalidResponse
        }
        guard code == 200 else { throw LyricsHTTPError.status(code) }
        return root
    }

    private static func searchResults(_ root: LyricsJSON) throws -> [LyricsJSON] {
        guard let songs = root["result"]?["songs"]?.array else {
            if root["result"]?["songCount"]?.long == 0 { throw LyricsProviderFailure.noMatch }
            throw LyricsProviderFailure.invalidResponse
        }
        return songs
    }

    // Keep version labels and non-Latin characters, including combining marks.
    private static func normalized(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: #"[^\p{L}\p{M}\p{N}]+"#, with: " ", options: .regularExpression).kTrimmed
    }

    private static let edition = LyricsRegex(
        #"(?:[(\[]|\s[-–—])\s*(tamil|telugu|kannada|malayalam|hindi|punjabi|marathi|bengali|bhojpuri|gujarati|odia|assamese|urdu|english|spanish|portuguese|french|german|italian|arabic|korean|japanese|mandarin|chinese|live|remix|acoustic|instrumental|karaoke|radio edit)\b"#,
        caseInsensitive: true
    )

    private static func editions(_ album: String) -> Set<String> {
        Set(edition.allMatches(in: album).map { $0.groupValues[1].lowercased() })
    }

    private static func recording(in songs: [LyricsJSON], for request: LyricsProviderRequest) -> Int? {
        let title = normalized(request.title)
        let artist = normalized(request.artist)
        let album = normalized(request.album ?? "")
        let wantedEditions = editions(request.album ?? "")
        guard !title.isEmpty, !artist.isEmpty else { return nil }
        var best: (id: Int, albumMatch: Bool, difference: Int)?
        for song in songs.prefix(10) {
            guard let id = song["id"]?.long, id > 0,
                  let name = song["name"]?.content, normalized(name.forLyricsSearch) == title,
                  let duration = song["duration"]?.long ?? song["dt"]?.long, duration > 0,
                  abs(duration - request.durationMs) <= 3_000,
                  let artists = song["artists"]?.array ?? song["ar"]?.array else { continue }
            let names = artists.compactMap { $0["name"]?.content.map(normalized) }
            guard names.contains(artist) || names.joined(separator: " ") == artist else { continue }
            let record = (song["album"] ?? song["al"])?["name"]?.content ?? ""
            guard editions(record) == wantedEditions else { continue }
            let sameAlbum = !album.isEmpty && normalized(record) == album
            let difference = abs(duration - request.durationMs)
            if let best {
                if best.albumMatch && !sameAlbum { continue }
                if best.albumMatch == sameAlbum && best.difference <= difference { continue }
            }
            best = (id, sameAlbum, difference)
        }
        return best?.id
    }

    private static func answer(_ root: LyricsJSON, duration: Int) throws -> LyricsProviderAnswer? {
        guard root["nolyric"] != .bool(true), root["uncollected"] != .bool(true) else { return nil }
        // Translation and transliteration fields cannot substitute for the original lyrics.
        var hasText = false
        var hasField = false
        for field in ["yrc", "klyric", "lrc"] {
            guard case .string(let raw) = root[field]?["lyric"] else { continue }
            hasField = true
            guard !raw.kIsBlank else { continue }
            hasText = true
            guard raw.utf8.count <= 512_000 else { continue }
            let lines = field == "lrc" ? LRCFormat.parse(raw) : KaraokeLRC.parse(raw)
            let sung = lines.filter { !$0.isGap }
            guard !sung.isEmpty, sung.contains(where: { $0.timeMs > 0 || $0.isWordSynced }),
                  sung.allSatisfy({ line in
                      line.timeMs >= 0 && line.timeMs < duration &&
                      (line.sungUntilMs ?? line.timeMs) <= duration + 1_000 &&
                      line.words.allSatisfy { $0.startMs >= line.timeMs && $0.endMs > $0.startMs && $0.endMs <= duration + 1_000 }
                  }) else { continue }
            return LyricsProviderAnswer(lines: lines)
        }
        if hasText { throw LyricsProviderFailure.noTiming }
        guard hasField else { throw LyricsProviderFailure.invalidResponse }
        return nil
    }
}
