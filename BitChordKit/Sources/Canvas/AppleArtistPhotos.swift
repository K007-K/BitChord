// Fetches verified Apple Music artist portraits by cross-checking artist catalogue titles against YouTube.

import BitChordCore
import Foundation
import os

private let artistPhotoLog = Logger(subsystem: "com.music.bitchord", category: "AppleArtistPhotos")

/// Verifies an Apple Music artist lookup shares at least one song or release title with YouTube.
public enum AppleArtistCatalogue {
    private static let diacritics = CharacterSet.nonBaseCharacters

    /// Normalizes names by stripping case, accents, and punctuation (`KR$NA` == `krsna`).
    public static func matchKey(_ name: String) -> String {
        let folded = name
            .lowercased()
            .replacingOccurrences(of: "$", with: "s")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    /// Reduces a release or track title to a normalized comparison key (minimum 4 chars).
    public static func titleKey(_ title: String) -> String? {
        let trimmed = title
            .split(separator: "(", maxSplits: 1).first.map(String.init) ?? title
        let noBrackets = trimmed
            .split(separator: "[", maxSplits: 1).first.map(String.init) ?? trimmed
        let clean = noBrackets
            .replacingOccurrences(of: " - Single", with: "", options: [.caseInsensitive, .anchored, .backwards])
            .replacingOccurrences(of: " - EP", with: "", options: [.caseInsensitive, .anchored, .backwards])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let key = matchKey(clean)
        return key.count >= 4 ? key : nil
    }

    /// Converts raw titles to unique comparison keys.
    public static func keys(from titles: [String]) -> Set<String> {
        Set(titles.compactMap(titleKey))
    }

    /// Extracts song and release (`MPRE…`) titles owned by the artist page.
    public static func titles(of page: ArtistPage) -> [String] {
        let shelfReleases = page.sections
            .flatMap(\.items)
            .filter { $0.browseId?.hasPrefix("MPRE") == true }
            .map(\.title)
        return page.songs.map(\.title) + shelfReleases
    }
}

/// Fetches and caches high-resolution `mzstatic.com` portraits for artists verified via `AppleArtistCatalogue`.
public actor AppleArtistPhotos {
    public static let shared = AppleArtistPhotos()

    private static let keyPrefix = "v2|"
    private static let matchesTried = 2
    private static let ogImageRegex = try? NSRegularExpression(
        pattern: #"property="og:image"\s+content="([^"]+)""#,
        options: [.caseInsensitive]
    )

    private let http: CanvasHTTP
    private var known: [String: String] = [:]

    public init(session: URLSession = BitChordHTTP.session) {
        self.http = CanvasHTTP(session: session)
    }

    /// Seeds cached photo answers (including verified misses) persisted across app launches.
    public func seed(_ entries: [String: String]) {
        for (key, url) in entries {
            guard key.hasPrefix(Self.keyPrefix), url.isEmpty || Self.isArtistPhoto(url) else { continue }
            if known[key] == nil { known[key] = url }
        }
    }

    /// Returns a snapshot of cached lookups for persistence.
    public func snapshot() -> [String: String] {
        known
    }

    /// Looks up the verified Apple Music portrait URL for `artistName`, or `nil` when absent or unproven.
    public func photo(for artistName: String, catalogue: @Sendable () async -> [String]) async -> String? {
        let keyName = AppleArtistCatalogue.matchKey(artistName)
        guard !keyName.isEmpty else { return nil }
        let cacheKey = Self.keyPrefix + keyName
        if let cached = known[cacheKey] {
            return cached.isEmpty ? nil : cached
        }
        let rawTitles = await catalogue()
        let titleKeys = AppleArtistCatalogue.keys(from: rawTitles)
        guard !titleKeys.isEmpty else { return nil }

        do {
            let resolved = try await lookup(artistName: artistName, matchKey: keyName, titleKeys: titleKeys)
            known[cacheKey] = resolved ?? ""
            return resolved
        } catch {
            if !(error is CancellationError) {
                artistPhotoLog.debug("AppleArtistPhotos lookup failed for \(artistName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
            return nil
        }
    }

    private func lookup(artistName: String, matchKey: String, titleKeys: Set<String>) async throws -> String? {
        guard let url = CanvasURL.make("https://itunes.apple.com/search", [
            ("term", artistName),
            ("entity", "musicArtist"),
            ("limit", "5"),
        ]) else {
            return nil
        }
        guard let body = await http.get(url, headers: ["User-Agent": CanvasHTTP.userAgent]),
              let root = CanvasJSON.parse(body)?.object,
              let results = root["results"]?.array
        else {
            return nil
        }

        var checked = 0
        for row in results {
            guard let obj = row.object,
                  let foundName = obj["artistName"]?.string,
                  AppleArtistCatalogue.matchKey(foundName) == matchKey,
                  let link = obj["artistLinkUrl"]?.string,
                  link.hasPrefix("https://music.apple.com/")
            else {
                continue
            }
            let artistId: Int64?
            if let num = obj["artistId"]?.double {
                artistId = Int64(num)
            } else if let str = obj["artistId"]?.string {
                artistId = Int64(str)
            } else {
                artistId = nil
            }
            guard let id = artistId else { continue }
            guard await sharesTitles(artistId: id, keys: titleKeys) else { continue }

            let cleanPage = link.split(separator: "?", maxSplits: 1).first.map(String.init) ?? link
            if let image = await ogImage(pageUrl: cleanPage) {
                return image
            }
            checked += 1
            if checked >= Self.matchesTried { break }
        }
        return nil
    }

    private func sharesTitles(artistId: Int64, keys: Set<String>) async -> Bool {
        guard !keys.isEmpty,
              let url = CanvasURL.make("https://itunes.apple.com/lookup", [
                  ("id", String(artistId)),
                  ("entity", "song"),
                  ("limit", "200"),
              ]),
              let body = await http.get(url, headers: ["User-Agent": CanvasHTTP.userAgent]),
              let root = CanvasJSON.parse(body)?.object,
              let rows = root["results"]?.array
        else {
            return false
        }
        for item in rows {
            guard let obj = item.object else { continue }
            if let track = obj["trackName"]?.string,
               let key = AppleArtistCatalogue.titleKey(track),
               keys.contains(key) {
                return true
            }
            if let collection = obj["collectionName"]?.string,
               let key = AppleArtistCatalogue.titleKey(collection),
               keys.contains(key) {
                return true
            }
        }
        return false
    }

    private func ogImage(pageUrl: String) async -> String? {
        guard let url = URL(string: pageUrl) else { return nil }
        guard let html = await http.get(url, headers: ["User-Agent": CanvasHTTP.userAgent]),
              let regex = Self.ogImageRegex
        else {
            return nil
        }
        let searchRange = NSRange(html.startIndex..<min(html.endIndex, html.index(html.startIndex, offsetBy: min(html.count, 65_536))), in: html)
        guard let match = regex.firstMatch(in: html, range: searchRange),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: html)
        else {
            return nil
        }
        let found = String(html[range])
        return Self.isArtistPhoto(found) ? found : nil
    }

    private static func isArtistPhoto(_ url: String) -> Bool {
        guard let afterThumb = url.components(separatedBy: "mzstatic.com/image/thumb/").dropFirst().first else {
            return false
        }
        let bucket = afterThumb.split(separator: "/", maxSplits: 1).first.map(String.init) ?? ""
        return bucket.hasPrefix("Features") || bucket.hasPrefix("AMCArtistImages")
    }
}
