// Queries lrc.red for Apple Music TTML lyrics by ISRC or metadata search.
import BitChordCore
import Foundation

/// Apple Music TTML (word/syllable-level and line-level) hosted at lrc.red, keyed by ISRC.
public struct LrcRedProvider: LyricsProvider {
    private static let base = "https://lrc.red/"
    private static let durationToleranceSeconds = 3.0
    private static let isrcRegex = LyricsRegex("[A-Z]{2}[A-Z0-9]{3}[0-9]{7}")
    private static let bracketedRegex = LyricsRegex(#"[(\[][^)\]]*[)\]]"#)
    private static let combiningMarksRegex = LyricsRegex(#"\p{Mn}+"#)
    private static let whitespaceRegex = LyricsRegex(#"[ \t\n\x0B\f\r]+"#)
    private static let artistSeparatorsRegex = LyricsRegex(
        #"[ \t]*(?:,|&|;|/|[ \t]+and[ \t]+|[ \t]+x[ \t]+|[ \t]+with[ \t]+|[ \t]+feat\.?[ \t]+|[ \t]+ft\.?[ \t]+)[ \t]*"#,
        caseInsensitive: true
    )

    private static let versionWords: Set<String> = [
        "live", "remix", "remixed", "mix", "acoustic", "unplugged", "instrumental",
        "karaoke", "cappella", "acapella", "demo", "edit", "version", "cover",
        "sped", "slowed", "reverb", "nightcore", "lofi", "orchestral", "extended",
    ]

    struct Hit: Hashable, Sendable {
        var isrc: String?
        var title: String?
        var artist: String?
        var album: String?
        var year: Int?
        var duration: Double?
    }

    private let http: LyricsHTTP

    public init(session: URLSession = BitChordHTTP.session) {
        http = LyricsHTTP(session: session)
    }

    static func documentURL(isrc: String) -> URL? {
        let code = isrc.kTrimmed.uppercased(with: Locale(identifier: "en_US_POSIX"))
        guard isrcRegex.matches(code) else { return nil }
        return URL(string: "\(base)s/\(code).ttml")
    }

    public func lyrics(for request: LyricsProviderRequest) async throws -> LyricsProviderAnswer? {
        let knownURL = request.isrc.flatMap(Self.documentURL(isrc:))
        if let knownURL, let lines = await document(at: knownURL) {
            let cleanISRC = request.isrc?.kTrimmed.uppercased(with: Locale(identifier: "en_US_POSIX"))
            return LyricsProviderAnswer(lines: lines, isrc: cleanISRC)
        }

        guard let hit = await search(request),
              let hitISRC = hit.isrc,
              let foundURL = Self.documentURL(isrc: hitISRC),
              foundURL != knownURL,
              let lines = await document(at: foundURL)
        else { return nil }

        let cleanISRC = hitISRC.kTrimmed.uppercased(with: Locale(identifier: "en_US_POSIX"))
        return LyricsProviderAnswer(lines: lines, isrc: cleanISRC)
    }

    public func lyrics(title: String, artist: String, durationMs: Int, isrc: String? = nil) async -> [LyricLine]? {
        let request = LyricsProviderRequest(videoId: "", title: title, artist: artist, durationMs: durationMs, isrc: isrc)
        return try? await lyrics(for: request)?.lines
    }

    private func document(at url: URL) async -> [LyricLine]? {
        guard let ttml = await LyricsSharedDocuments.fetch(url, using: http) else { return nil }
        return TTMLLyrics.parse(ttml).nonEmpty
    }

    private func search(_ request: LyricsProviderRequest) async -> Hit? {
        guard let hits = await searchHits(title: request.title, artist: request.artist) else { return nil }
        return Self.best(hits, title: request.originalTitle ?? request.title, artist: request.artist,
                         durationMs: request.durationMs, album: request.album)
    }

    private func searchHits(title: String, artist: String) async -> [Hit]? {
        let query = "\(title) \(artist)".kTrimmed
        guard !query.isEmpty,
              let url = LyricsURL.make(Self.base + "search.json", [("q", query)]),
              let body = await http.get(url)
        else { return nil }
        return Self.parseHits(body)
    }

    /// Haptics additionally require a unique recording and exact, unmodified credits.
    /// Only fetch metadata, never the lyric document or audio.
    public func hapticRecording(title: String, artist: String, album: String, seconds: Double) async -> String? {
        guard seconds.isFinite, seconds > 0, !title.kTrimmed.isEmpty, !artist.kTrimmed.isEmpty,
              !Task.isCancelled, let hits = await searchHits(title: title, artist: artist),
              !Task.isCancelled else { return nil }
        let hasAlbum = !album.kTrimmed.isEmpty
        func same(_ field: String?, _ expected: String) -> Bool {
            field?.kTrimmed.caseInsensitiveCompare(expected.kTrimmed) == .orderedSame
        }
        var recording: String?
        for hit in hits {
            // Never strip a featured artist or edition. Two editions can be the same length.
            guard same(hit.title, title), same(hit.artist, artist),
                  !hasAlbum || same(hit.album, album),
                  let length = hit.duration, abs(length - seconds) <= 1 else { continue }
            if !hasAlbum, let record = hit.album,
               !Self.versionOf(record).isSubset(of: Self.versionOf(title)) { return nil }
            guard let code = ResolvedStream.recordingCode(hit.isrc),
                  recording == nil || recording == code else { return nil }
            recording = code
        }
        return recording
    }

    static func parseHits(_ body: String) -> [Hit] {
        guard let root = LyricsJSON.parse(body)?.object,
              let list = root["hits"]?.array
        else { return [] }
        return list.compactMap(\.object).map { obj in
            Hit(
                isrc: obj["isrc"]?.content,
                title: obj["title"]?.content,
                artist: obj["artist"]?.content,
                album: obj["album"]?.content,
                year: obj["year"]?.long,
                duration: obj["duration"]?.double
            )
        }
    }

    static func best(_ hits: [Hit], title: String, artist: String, durationMs: Int, album: String? = nil) -> Hit? {
        let seconds = Double(durationMs) / 1000
        let wantedAlbum = album.map(normalized)
        let wantedTitle = normalized(title)
        let wantedArtist = normalized(artist)
        let language = LyricLanguage.requested(title, album)
        var winner: Hit?
        var rank: (Int, Int, Int, Int, Double)?
        for hit in hits {
            guard let name = hit.title, hit.artist?.kIsBlank == false || artist.kIsBlank,
                  let code = hit.isrc, documentURL(isrc: code) != nil,
                  matches(title: title, artist: artist, candidate: name, by: hit.artist),
                  !LyricLanguage.conflicts(language, name, hit.album) else { continue }
            let measured = hit.duration.flatMap { $0.isFinite && $0 > 0 && seconds > 0 ? $0 : nil }
            let distance = measured.map { abs($0 - seconds) }
            if let distance, distance > durationToleranceSeconds { continue }
            let score = (normalized(name) == wantedTitle ? 0 : 1,
                         normalized(hit.artist ?? "") == wantedArtist ? 0 : 1,
                         distance == nil ? 1 : 0,
                         wantedAlbum != nil && hit.album.map(normalized) == wantedAlbum ? 0 : 1,
                         distance ?? .infinity)
            if let rank, score >= rank { continue }
            winner = hit
            rank = score
        }
        return winner
    }

    /// Compare the search names and the edition before considering a timing upgrade.
    static func matches(title: String, artist: String, candidate: String?, by candidateArtist: String?) -> Bool {
        let artists = artistsOf(artist)
        if let candidateArtist, !candidateArtist.kIsBlank, !artists.isEmpty,
           artists.isDisjoint(with: artistsOf(candidateArtist)) { return false }
        guard let candidate, !candidate.kIsBlank else { return true }
        let cleaned = title.forLyricsSearch
        guard coreOf(candidate.forLyricsSearch) == coreOf(cleaned),
              versionOf(candidate) == versionOf(title),
              !LyricLanguage.conflicts(LyricLanguage.requested(title, nil), candidate, nil) else { return false }
        let guests = featuredArtists(candidate)
        let expected = featuredArtists(title)
        if !guests.isEmpty && !guests.isSubset(of: artists.union(expected)) { return false }
        return expected.isEmpty || expected.isSubset(of: guests.union(artistsOf(candidateArtist ?? "")))
    }

    private static func featuredArtists(_ title: String) -> Set<String> {
        guard let range = title.range(of: #"\b(?:feat(?:uring)?|ft)\.?\s+"#, options: [.regularExpression, .caseInsensitive]) else { return [] }
        let guest = title[range.upperBound...].prefix { $0 != ")" && $0 != "]" }
        return artistsOf(String(guest))
    }

    private static func coreOf(_ title: String) -> String {
        let stripped = bracketedRegex.replacing(in: title, with: " ").kSubstringBefore(" - ")
        let normalized = normalized(stripped)
        return normalized.isEmpty ? self.normalized(title) : normalized
    }

    private static func versionOf(_ title: String) -> Set<String> {
        let bracketMatches = bracketedRegex.allMatches(in: title).map(\.value).joined(separator: " ")
        let suffix = title.kSubstringAfter(" - ", missing: "")
        let words = normalized("\(bracketMatches) \(suffix)")
            .split(separator: " ")
            .map(String.init)
        return Set(words.filter { versionWords.contains($0) })
    }

    private static func artistsOf(_ artist: String) -> Set<String> {
        let split = artistSeparatorsRegex.replacing(in: artist, with: "\u{1F}")
        return Set(
            split.components(separatedBy: "\u{1F}")
                .map(normalized)
                .filter { !$0.isEmpty }
        )
    }

    private static func normalized(_ value: String) -> String {
        let decomposed = value.decomposedStringWithCanonicalMapping
        let withoutMarks = combiningMarksRegex.replacing(in: decomposed, with: "")
            .lowercased(with: Locale(identifier: "en_US_POSIX"))
        var mapped = ""
        mapped.reserveCapacity(withoutMarks.count)
        for scalar in withoutMarks.unicodeScalars {
            if scalar.kIsLetterOrDigit {
                mapped.unicodeScalars.append(scalar)
            } else {
                mapped.append(" ")
            }
        }
        return whitespaceRegex.replacing(in: mapped, with: " ").kTrimmed
    }
}
