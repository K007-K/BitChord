// Looks up optional NetEase lyrics and validates recording identity and timing before display.
import BitChordCore
import Foundation

struct NetEaseProvider: LyricsProvider {
    private let http: LyricsHTTP
    private let base: String?

    init(session: URLSession) {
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
            // Both requests share one budget, including time spent matching the recording.
            let deadline = ProcessInfo.processInfo.systemUptime + LyricsHTTP.standardDeadline
            stage = "search"
            let search = LyricsURL.make(base + "/api/search/get/web", [
                ("s", request.title + " " + request.artist), ("type", "1"), ("limit", "10"), ("offset", "0")
            ])
            let result = try await response(search, deadline: deadline)
            guard let songs = result["result"]?["songs"]?.array else {
                if result["result"]?["songCount"]?.long == 0 { throw LyricsProviderFailure.noMatch }
                throw LyricsProviderFailure.invalidResponse
            }
            guard let id = Self.recording(in: songs, for: request) else { throw LyricsProviderFailure.noMatch }

            stage = "lyrics"
            let lyrics = LyricsURL.make(base + "/api/song/lyric", [
                ("id", String(id)), ("lv", "-1"), ("kv", "-1"), ("yv", "-1")
            ])
            let body = try await response(lyrics, deadline: deadline)
            let answer = try Self.answer(body, duration: request.durationMs)
            try Task.checkCancellation()
            TrackLog.d("Lyrics", "NetEase stage=lyrics result=\(answer == nil ? "noLyrics" : "found")", about: request.videoId)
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
