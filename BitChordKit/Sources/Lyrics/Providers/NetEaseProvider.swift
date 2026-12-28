// Looks up optional NetEase lyrics and validates recording identity and timing before display.
import Foundation
import os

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
        guard let base, !request.title.kIsBlank, !request.artist.kIsBlank, request.durationMs > 0 else { return nil }
        do {
            return try await withLyricsDeadline(LyricsHTTP.standardDeadline) {
                let search = LyricsURL.make(base + "/api/search/get/web", [
                    ("s", request.title + " " + request.artist), ("type", "1"), ("limit", "10"), ("offset", "0")
                ])
                guard let text = await http.get(search), !Task.isCancelled,
                      let id = Self.recording(in: text, for: request) else { return nil }
                let lyrics = LyricsURL.make(base + "/api/song/lyric", [
                    ("id", String(id)), ("lv", "-1"), ("kv", "-1"), ("yv", "-1")
                ])
                guard let body = await http.get(lyrics), !Task.isCancelled else { return nil }
                return Self.answer(body, duration: request.durationMs)
            }
        } catch {
            if !(error is CancellationError) { lyricsLog.debug("NetEase lyrics lookup timed out") }
            throw error
        }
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

    private static func recording(in text: String, for request: LyricsProviderRequest) -> Int? {
        guard let root = LyricsJSON.parse(text), root["code"]?.long == 200,
              let songs = root["result"]?["songs"]?.array else { return nil }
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

    private static func answer(_ text: String, duration: Int) -> LyricsProviderAnswer? {
        guard let root = LyricsJSON.parse(text), root["code"]?.long == 200,
              root["nolyric"] != .bool(true), root["uncollected"] != .bool(true) else { return nil }
        // Translation and transliteration fields cannot substitute for the original lyrics.
        for field in ["yrc", "klyric", "lrc"] {
            guard let raw = root[field]?["lyric"]?.content, !raw.kIsBlank,
                  raw.utf8.count <= 512_000 else { continue }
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
        return nil
    }
}
