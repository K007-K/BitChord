// Resolves verified Apple Music portraits and looping video for artist headers.

import BitChordCore
import Foundation
import os

public struct AppleArtistArt: Sendable {
    public let heroURL: URL?
    public let canvas: CanvasArtwork?
}

public actor AppleArtistArtRepository {
    public static let shared = AppleArtistArtRepository()

    private final class Entry {
        let art: AppleArtistArt?
        init(_ art: AppleArtistArt?) { self.art = art }
    }

    private let cache = NSCache<NSString, Entry>()
    private let log = Logger(subsystem: "com.music.bitchord", category: "AppleArtistArt")

    private init() {
        cache.countLimit = 64
    }

    /// Two channels with the same name can have different catalogues. Cache only by channel.
    public func art(for page: DetailPage) async -> AppleArtistArt? {
        guard page.type == .artist, !page.browseId.isEmpty else { return nil }
        let key = page.browseId as NSString
        if let entry = cache.object(forKey: key) { return entry.art }

        let name = AppleArtistCatalogue.matchKey(page.title)
        let titles = AppleArtistCatalogue.titles(songs: page.songs.value ?? [], sections: page.sections)
        let keys = AppleArtistCatalogue.keys(from: titles)
        guard !name.isEmpty, !keys.isEmpty else { return nil }

        do {
            let art = try await AppleArtistPhotos.shared.lookup(
                artistName: page.title, matchKey: name, titleKeys: keys
            ) { try Self.parse($0) }
            try Task.checkCancellation()
            cache.setObject(Entry(art), forKey: key)
            return art
        } catch {
            // Keep transient network failures and unrecognised responses eligible for a retry.
            if !Task.isCancelled {
                log.debug("Artist header lookup failed: \(error.localizedDescription, privacy: .public)")
            }
            return nil
        }
    }

    private typealias Object = [String: Any]

    private static func parse(_ html: String) throws -> AppleArtistArt? {
        guard let marker = html.range(of: #"id="serialized-server-data""#),
              let start = html[marker.upperBound...].firstIndex(of: ">"),
              let end = html[start...].range(of: "</script>")?.lowerBound else {
            throw URLError(.cannotParseResponse)
        }
        let data = Data(html[html.index(after: start)..<end].utf8)
        guard let header = findHeader(in: try JSONSerialization.jsonObject(with: data)) else {
            throw URLError(.cannotParseResponse)
        }

        let still = header["artwork"] as? Object ?? header["colorBackdropArtwork"] as? Object
        let hero = portrait(still?["dictionary"] as? Object)
        let video = header["videoArtwork"] as? Object
        let clips = video?["dictionary"] as? Object
        let square = clips?["motionArtistSquare1x1"] as? Object
        let canvas = (square?["video"] as? String).flatMap { value -> CanvasArtwork? in
            guard let url = URL(string: value), url.scheme == "https",
                  url.host?.hasSuffix(".apple.com") == true || url.host?.hasSuffix(".mzstatic.com") == true,
                  url.pathExtension.lowercased() == "m3u8" else { return nil }
            return CanvasArtwork(url: value)
        }
        guard hero != nil || canvas != nil else { return nil }
        return AppleArtistArt(heroURL: hero, canvas: canvas)
    }

    /// The enclosing sections vary by storefront. Only the artist header carries artistLogo,
    /// including when its value is null. Ignore videos attached to releases further down the page.
    private static func findHeader(in node: Any) -> Object? {
        if let object = node as? Object {
            if object["artistLogo"] != nil { return object }
            for value in object.values {
                if let header = findHeader(in: value) { return header }
            }
        } else if let array = node as? [Any] {
            for value in array {
                if let header = findHeader(in: value) { return header }
            }
        }
        return nil
    }

    private static func portrait(_ art: Object?) -> URL? {
        guard let template = art?["url"] as? String, template.contains("{w}"),
              let width = art?["width"] as? Int, width > 0,
              let height = art?["height"] as? Int, height > 0 else { return nil }
        let scaledHeight = 1200 * Double(height) / Double(width)
        guard (1...4096).contains(scaledHeight) else { return nil }
        let raw = template.replacingOccurrences(of: "{w}", with: "1200")
            .replacingOccurrences(of: "{h}", with: String(Int(scaledHeight)))
            .replacingOccurrences(of: "{c}", with: "bb")
            .replacingOccurrences(of: "{f}", with: "jpg")
        guard let url = URL(string: raw), url.scheme == "https",
              url.host?.hasSuffix(".mzstatic.com") == true else { return nil }
        return url
    }
}
