import Foundation
import Observation
import BitChordCore

// Ports data/sources/addon/AddonClient.kt.

/// Why an addon call didn't produce an answer. The split mirrors ``SourceHealth``: a rejection is
/// something retrying won't fix, unavailability is a server having a bad minute, and not-found is
/// the protocol's way of saying "I don't hold that" — a miss, not a fault.
public enum AddonError: LocalizedError, Hashable, Sendable {
    /// The server explicitly challenged the app with WWW-Authenticate: BitChord.
    case verificationRequired
    /// Android `AddonException`: the addon or its URL is wrong in a way retrying won't fix.
    case rejected(String)
    /// Android `AddonUnavailable`: down or overloaded. Worth asking again next track.
    case unavailable(String)
    case rateLimited
    /// Android `AddonNotFound`: the addon answered and does not have what was asked for.
    case notFound

    public var errorDescription: String? {
        switch self {
        case .verificationRequired: return AddonClient.bitChordAuthUnsupportedReason
        case .rejected(let reason), .unavailable(let reason): return reason
        case .rateLimited: return "This addon is rate limiting BitChord"
        case .notFound: return "Not held by this addon"
        }
    }
}

/// Shared by one source environment, including temporary editor clients. The path
/// distinguishes addons on the same host. Never persist or log the keys.
@Observable
final class AddonCooldowns: @unchecked Sendable {
    private let lock = NSLock()
    @ObservationIgnored private var deadlines: [String: Date] = [:]

    func deadline(for base: String) -> Date? {
        access(keyPath: \.deadlines)
        return lock.withLock {
            guard let end = deadlines[base], end > Date() else { return nil }
            return end
        }
    }

    func extend(_ base: String, by delay: TimeInterval) {
        let end = Date().addingTimeInterval(delay)
        withMutation(keyPath: \.deadlines) {
            lock.withLock {
                deadlines[base] = max(deadlines[base] ?? end, end)
            }
        }
        // Wake Settings once at expiry, without polling or retrying a provider.
        Task { [weak self] in
            do {
                while end.timeIntervalSinceNow > 0 {
                    let wait = min(end.timeIntervalSinceNow, 86_400)
                    try await Task.sleep(for: .seconds(wait), tolerance: .zero)
                }
                self?.removeExpired()
            } catch {
                if !(error is CancellationError) { SourcesLog.w("Addon cooldown timer stopped") }
            }
        }
    }

    private func removeExpired() {
        withMutation(keyPath: \.deadlines) {
            lock.withLock {
                let now = Date()
                deadlines = deadlines.filter { $0.value > now }
            }
        }
    }
}

/// A renewed URL and its original address use the same deadline.
struct AddonCooldown: Sendable {
    private let store: AddonCooldowns
    private let key: String

    init(_ url: String, in store: AddonCooldowns) {
        self.store = store
        key = SourceRegistry.canonicalUrl(AddonClient.normalizeBase(url))
    }

    var deadline: Date? { store.deadline(for: key) }

    func extend(by delay: TimeInterval) { store.extend(key, by: delay) }

    /// Discovery and renewal make a single attempt without inline retries.
    func check(_ response: HTTPURLResponse) throws {
        guard response.statusCode == 429 else { return }
        let delay = AddonClient.serverDelay(response.value(forHTTPHeaderField: "Retry-After"))
        extend(by: max(delay ?? AddonClient.defaultCooldown, AddonClient.backoffBase))
        throw AddonError.rateLimited
    }
}

/// One addon server, and every question the app knows how to ask it.
///
/// Three endpoints, all GETs returning JSON. One instance is held per configured source, so the
/// manifest and the answers shaped by it survive across tracks; everything goes through
/// ``SharedCalls`` so a caller that gives up (the resolver races sources and cancels the losers)
/// doesn't waste a request that already reached somebody's server.
final class AddonClient: @unchecked Sendable {
    /// Where this addon lives, with `/manifest.json` and trailing slashes off.
    let baseUrl: String

    private let leased: Bool
    private let session: URLSession
    private let sourceID: String?
    private let atmosWanted: @Sendable () async -> Bool
    private let manifests: SharedCalls<AddonManifest>
    private let searches: SharedCalls<AddonSearchResponse>
    private let streams: SharedCalls<AddonStream>

    let cooldown: AddonCooldown
    private let quietLock = NSLock()
    /// Learned when an endpoint rejects requests with `401` + `WWW-Authenticate: BitChord`.
    private var authRejected = false
    /// A change to a source preference or the global Atmos switch takes effect immediately.
    private struct RequestKey: Hashable {
        let tier: String
        let quality: String?
        let atmos: String?
        let immersive: Bool
        let atmosOnly: Bool
    }
    private var settingsMemo: [RequestKey: (at: Date, params: [(String, String)])] = [:]
    /// Long enough to cover one resolve's burst of settings calls, short enough that a fresh
    /// manifest (new TTL) is picked up on the very next look.
    private static let settingsMemoLifetime: TimeInterval = 1

    var learnedAuthRejection: Bool {
        quietLock.withLock { authRejected }
    }

    init(
        baseUrl rawBaseUrl: String,
        session: URLSession,
        sourceID: String? = nil,
        leased: Bool = false,
        cooldown: AddonCooldown? = nil,
        atmosWanted: @escaping @Sendable () async -> Bool
    ) {
        baseUrl = Self.normalizeBase(rawBaseUrl)
        self.session = session
        self.sourceID = sourceID
        self.leased = leased
        self.cooldown = cooldown ?? AddonCooldown(rawBaseUrl, in: AddonCooldowns())
        self.atmosWanted = atmosWanted
        let log: @Sendable (String) -> Void = { SourcesLog.d($0) }
        manifests = SharedCalls(ttl: Self.manifestTTL, log: log)
        searches = SharedCalls(ttl: Self.searchTTL, log: log)
        streams = SharedCalls(ttl: Self.streamTTL, log: log)
    }

    // MARK: Manifest

    /// What the addon says it is, or a failure explaining why it can't be used.
    ///
    /// Strict about two things: an addon with no `id` can't be stored or told apart from another,
    /// and one that can't be searched can't take a track from a query to audio. Failing here means
    /// the Sources screen can say so while the user is still looking at the URL they pasted.
    func manifest() async -> Result<AddonManifest, Error> {
        let base = baseUrl
        return await manifests.get(base, describe: { "▶ addon manifest(\(Self.redact(base)))" }) { [self] in
            let fetched: Result<AddonManifest, Error> = await fetch(Self.manifestURL(base), as: AddonManifest.self)
            switch fetched {
            case .success(let manifest):
                if manifest.id.nonBlank == nil {
                    return .failure(AddonError.rejected("That URL answered, but not with an addon manifest"))
                }
                if !manifest.isPlayable {
                    let declared = manifest.resources.joined(separator: ", ")
                    return .failure(AddonError.rejected("This addon declares \(declared) — BitChord needs search"))
                }
                return .success(manifest)
            case .failure(AddonError.notFound):
                // A manifest 404 is not "no such track", it is "no addon here".
                return .failure(AddonError.rejected("No manifest at that URL"))
            case .failure(let error):
                return .failure(error)
            }
        }
    }

    /// Whether `/search` answers, asked without reference to a manifest — the second opinion for
    /// an addon that never published one. Returns the row count; zero is a success.
    func probeSearch() async -> Result<Int, Error> {
        guard let url = endpoint(["search"], [("q", Self.probeQuery)]) else {
            return .failure(AddonError.rejected("That is not a usable address"))
        }
        return await fetch(url, as: AddonSearchResponse.self).map(\.tracks.count)
    }

    // MARK: Search and stream

    /// Tracks the addon holds for `query`. The protocol has no limit parameter; trimming is the
    /// caller's job.
    ///
    /// Optional `title` and `artist` ride along beside `q` (matching Android `AddonClient`) so addons
    /// can disambiguate multi-word titles across artists.
    func search(_ query: String, tier: String, preferences: AddonPreferences? = nil, title: String = "", artist: String = "", atmosOnly: Bool = false) async -> Result<[AddonTrack], Error> {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .success([]) }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let params = await settings(for: tier, preferences: preferences, atmosOnly: atmosOnly)
        var queryParams = params
        if !trimmedTitle.isEmpty { queryParams.append(("title", trimmedTitle)) }
        if !trimmedArtist.isEmpty { queryParams.append(("artist", trimmedArtist)) }
        queryParams.append(("q", trimmed))
        guard let url = endpoint(["search"], queryParams) else {
            return .failure(AddonError.rejected("That is not a usable address"))
        }
        let base = baseUrl
        // The parameters are in the key because they are in the request: the same query at a
        // different quality is a different question.
        return await searches.get(
            sharedCallKey(trimmed, trimmedTitle, trimmedArtist, Self.describe(params)),
            describe: { "▶ addon search(\(Self.redact(base))) q=\"\(trimmed)\" tier=\(tier)" }
        ) { [self] in
            await fetch(url, as: AddonSearchResponse.self)
        }.map(\.tracks)
    }

    /// A playable URL for one of this addon's own track ids. The id goes in as one path segment, so
    /// an id holding `/` or `?` can't rewrite the request into another endpoint.
    func stream(_ trackId: String, tier: String, preferences: AddonPreferences? = nil, atmosOnly: Bool = false) async -> Result<AddonStream, Error> {
        let params = await settings(for: tier, preferences: preferences, atmosOnly: atmosOnly)
        guard let url = endpoint(["stream", trackId], params) else {
            return .failure(AddonError.rejected("That is not a usable address"))
        }
        let base = baseUrl
        return await streams.get(
            // A stereo start must not answer the immersive retry from its five-minute cache.
            // Repeated retries still coalesce and retain their own completed answer.
            sharedCallKey(trackId, Self.describe(params), atmosOnly ? "atmos" : "normal"),
            describe: { "▶ addon stream(\(Self.redact(base))) id=\(trackId) tier=\(tier)" }
        ) { [self] in
            await fetch(url, as: AddonStream.self)
        }.map { response in
            var answer = response
            answer.requestedQuality = params.first { $0.0 == Self.qualityKey }?.1
            answer.requestedAtmos = params.first { $0.0 == Self.atmosKey }?.1
            return answer
        }
    }

    // MARK: Settings passthrough

    /// The query parameters that travel with every request.
    ///
    /// The addon's declared defaults go on first, because that is what the reference host sends
    /// when the user changed nothing. Then `quality` is set to what is actually being asked for,
    /// negotiated against the addon's own option list when it enumerates one (an addon whose
    /// options are `high|normal|low` understands none of `LOSSLESS/HIGH/LOW`). The manifest is read
    /// best-effort: a briefly unreachable manifest costs a tier hint, not the search. Last comes the
    /// `atmos` hint.
    private func settings(for tier: String, preferences: AddonPreferences?, atmosOnly: Bool) async -> [(String, String)] {
        let fullQuality = tier.uppercased() == Self.tierLossless
        let immersive = fullQuality ? await atmosWanted() : false
        let key = RequestKey(tier: tier, quality: preferences?.quality, atmos: preferences?.atmos,
                             immersive: immersive, atmosOnly: atmosOnly)
        if let memo = quietLock.withLock({ settingsMemo[key] }),
           Date().timeIntervalSince(memo.at) < Self.settingsMemoLifetime {
            return memo.params
        }
        let schema = try? await manifest().get()
        let declared = schema?.settings ?? []
        var choices = preferences ?? AddonPreferences()
        if let schema { choices.refresh(from: schema) }
        var params: [(String, String)] = []
        func set(_ key: String, _ value: String) {
            if let index = params.firstIndex(where: { $0.0 == key }) {
                params[index].1 = value
            } else {
                params.append((key, value))
            }
        }
        for setting in declared {
            guard let key = setting.key.nonBlank, let value = setting.defaultValue else { continue }
            set(key, value)
        }
        let setting = declared.first { $0.key == Self.atmosKey }
        let mode = choices.atmosModes.first { $0.value == choices.atmos }
        let stereo = !immersive || mode?.isOff == true
        let options = choices.qualities.filter { !stereo || !$0.isImmersive }
        // A stereo answer is already playing. In automatic quality mode, ask for
        // the manifest's immersive value on both retry calls, even if it is opaque.
        let preferred = fullQuality ? options.first { $0.value == choices.quality } : nil
        let defaultOff = setting?.defaultValue.map { AddonSetting.Option(value: $0).isOff } ?? false
        let tryMix = atmosOnly && !stereo && preferences?.quality == nil && (mode != nil || !defaultOff)
        let pick = preferred ?? (tryMix ? options.first(where: \.isImmersive) : nil)
        if tier.nonBlank != nil {
            set(Self.qualityKey, pick?.value ?? Self.matchTier(tier, options: options) ?? tier)
        }

        // Atmos is independent of resolution. Respect explicit wire values,
        // including an addon's own spelling for off. Never infer strict mode.
        if stereo {
            if let off = choices.atmosModes.first(where: { $0.isOff }) {
                set(Self.atmosKey, off.value)
            } else if setting != nil {
                set(Self.atmosKey, "0")
            } else {
                params.removeAll { $0.0 == Self.atmosKey }
            }
        } else if let mode {
            set(Self.atmosKey, mode.value)
        } else if pick?.isImmersive == true || setting?.defaultValue == nil {
            if let auto = choices.atmosModes.first(where: { $0.value.lowercased() == Self.atmosAuto }) {
                set(Self.atmosKey, auto.value)
            } else if pick?.isImmersive == true, let enabled = choices.atmosModes.first(where: {
                ["on", "1", "true", "always"].contains($0.value.lowercased())
            }) {
                set(Self.atmosKey, enabled.value)
            } else if choices.atmosModes.isEmpty {
                set(Self.atmosKey, Self.atmosAuto)
            } else if pick?.isImmersive == true {
                params.removeAll { $0.0 == Self.atmosKey }
            }
        }
        quietLock.withLock { settingsMemo[key] = (Date(), params) }
        return params
    }

    /// The option that best answers a request for `tier`, ranking Hi-Res Lossless above plain CD
    /// lossless regardless of option ordering; failing a match, falls back to high/first option.
    static func matchTier(_ tier: String, options: [String]) -> String? {
        matchTier(tier, options: options.map { AddonSetting.Option(value: $0) })
    }

    static func matchTier(_ tier: String, options: [AddonSetting.Option]) -> String? {
        guard !options.isEmpty else { return nil }
        let upperTier = tier.uppercased()
        if upperTier == tierLossless {
            return bestLosslessOption(in: options)
                ?? matchWords(highWords, in: options)
                ?? options.first?.value
        }
        if let exact = options.first(where: { $0.value.caseInsensitiveCompare(tier) == .orderedSame }) {
            return exact.value
        }
        let wanted = upperTier == tierLow ? lowWords : highWords
        return matchWords(wanted, in: options)
    }

    private static func bestLosslessOption(in options: [AddonSetting.Option]) -> String? {
        var best: (score: Int, value: String)?
        for option in options {
            let score = losslessOptionScore(option)
            guard score > 0 else { continue }
            if best == nil || score > best!.score {
                best = (score, option.value)
            }
        }
        return best?.value
    }

    private static func losslessOptionScore(_ option: AddonSetting.Option) -> Int {
        let text = option.searchText.lowercased()
        let hiResScore = ModuleSource.hiResRank(text)
        if hiResScore > 0 { return hiResScore }
        if addonMaxWords.contains(where: { text.contains($0) }),
           !lossyOrLowHints.contains(where: { text.contains($0) }) {
            return 90
        }
        if option.value.caseInsensitiveCompare(tierLossless) == .orderedSame { return 20 }
        if losslessWords.contains(where: { text.contains($0) }) { return 10 }
        return 0
    }

    private static func matchWords(_ words: [String], in options: [AddonSetting.Option]) -> String? {
        options.first { option in
            let text = option.searchText.lowercased()
            return words.contains { text.contains($0) }
        }?.value
    }

    // MARK: Transport

    /// `{base}/{segments…}?{params}`, every part properly encoded.
    func endpoint(_ segments: [String], _ params: [(String, String)]) -> URL? {
        guard var components = URLComponents(string: baseUrl), let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https", components.host?.isEmpty == false else { return nil }
        var path = components.percentEncodedPath.trimmingTrailing("/")
        for segment in segments {
            path += "/" + (segment.addingPercentEncoding(withAllowedCharacters: Self.segmentAllowed) ?? segment)
        }
        components.percentEncodedPath = path
        var query = components.percentEncodedQuery.map { $0.isEmpty ? [] : [$0] } ?? []
        for (key, value) in params {
            query.append(Self.queryEncode(key) + "=" + Self.queryEncode(value))
        }
        components.percentEncodedQuery = query.isEmpty ? nil : query.joined(separator: "&")
        return components.url
    }

    private func fetch<T: Decodable>(_ url: URL, as type: T.Type) async -> Result<T, Error> {
        let started = ContinuousClock.now
        // The host and the endpoint (`/search`, `/stream/<id>`), never the token-bearing base path.
        let call = Self.redact(url.absoluteString) + endpoint(of: url)
        do {
            let data = try await body(url, search: type == AddonSearchResponse.self)
            let decoded = try JSONDecoder().decode(T.self, from: data)
            SourcesLog.d("  ✓ addon call \(call) answered in \(TrackLog.ms(since: started))ms")
            return .success(decoded)
        } catch {
            if !(error is CancellationError), (error as? AddonError) != .notFound {
                // A miss is not worth a line; everything else is — this is the only place that
                // knows why an addon didn't answer.
                SourcesLog.w("  ✗ addon call failed \(call) after \(TrackLog.ms(since: started))ms: \(error.localizedDescription)")
            }
            return .failure(error)
        }
    }

    /// The part of `url`'s path after this addon's base: the endpoint, without the token.
    private func endpoint(of url: URL) -> String {
        let full = url.absoluteString.before("?")
        return full.hasPrefix(baseUrl) ? String(full.dropFirst(baseUrl.count)) : ""
    }

    /// Wait out brief throttling, but never hold a search through a long backoff. Keep the
    /// server's deadline even when this caller gives up. Cached results don't pass through here.
    private func body(_ url: URL, search: Bool) async throws -> Data {
        var attempt = 0
        while true {
            try Task.checkCancellation()
            let wait = cooldown.deadline?.timeIntervalSinceNow ?? 0
            if wait > 0 {
                guard wait <= Self.backoffCap, !search || (attempt > 0 && wait <= Self.searchRetryLimit) else {
                    throw AddonError.rateLimited
                }
                try await Task.sleep(for: .seconds(wait))
                continue // Another request may have extended the deadline.
            }

            var request = URLRequest(url: url)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue(BitChordHTTP.UserAgent.addon, forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = Self.callTimeout
            if leased {
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
            }
            // During initial discovery SourceFormats already received the editor's routed session.
            let session = try sourceID.flatMap { try AddonProxyStore.shared.session(for: $0) } ?? self.session
            let (data, response) = try await withDeadline(Self.callTimeout) { [session, request] in
                try await AddonAddress.data(for: request, using: session)
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            switch status {
            case 200..<300:
                guard let text = String(data: data, encoding: .utf8), text.nonBlank != nil else {
                    throw AddonError.rejected("Empty response")
                }
                return data
            case 404:
                throw AddonError.notFound
            // A 5xx is a bad minute and will be tried again next track; a 4xx is the app asking for
            // something it will never be given. The Sources screen renders the two differently.
            case 500...:
                throw AddonError.unavailable("HTTP \(status)")
            case 429:
                let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After")
                let stated = Self.serverDelay(header)
                let delay = max(stated ?? Self.retryAfter(nil, attempt: attempt), Self.backoffBase)
                let retry = search
                    ? attempt == 0 && delay <= Self.searchRetryLimit
                    : attempt < Self.maxRetries && delay <= Self.backoffCap
                cooldown.extend(by: retry || stated != nil ? delay : Self.defaultCooldown)
                guard retry else { throw AddonError.rateLimited }
                attempt += 1
            default:
                let failure = Self.httpError(status: status, response: response as? HTTPURLResponse)
                if failure == .verificationRequired {
                    quietLock.withLock { authRejected = true }
                } else if leased, [401, 403, 410].contains(status) {
                    throw AddonRenewal.Refusal(reason: failure)
                }
                throw failure
            }
        }
    }

    /// Retry-After can be delta seconds or an HTTP date. The inline wait cap must never
    /// shorten the server's quiet period.
    fileprivate static func serverDelay(_ header: String?) -> TimeInterval? {
        guard let value = header?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if let seconds = Double(value), seconds.isFinite, seconds >= 0 { return seconds }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value)?.timeIntervalSinceNow
    }

    /// Bounded delay for retries within a call.
    static func retryAfter(_ header: String?, attempt: Int) -> TimeInterval {
        let stated = serverDelay(header)
        let backoff = backoffBase * Double(1 << attempt)
        return min(max(stated ?? backoff, backoffBase), backoffCap)
    }

    // MARK: Lifecycle

    /// Everything held about this addon, dropped: reached when the source is edited or removed.
    func clear() async {
        await manifests.clear()
        await searches.clear()
        await streams.clear()
        quietLock.withLock {
            authRejected = false
            settingsMemo = [:]
        }
    }

    /// Recheck provider policy in Settings without evicting track answers, cancelling
    /// in-flight requests or resetting the server's rate limit.
    func prepareForHealthCheck() async {
        await manifests.clearCompleted()
        quietLock.withLock {
            settingsMemo.removeAll()
            authRejected = false
        }
    }

    private func clearAuthRejection() {
        quietLock.withLock { authRejected = false }
    }

    /// Makes the next catalogue and stream lookups real requests without disturbing one in flight —
    /// the listener's explicit "Upgrade quality", which must recover from a cached empty answer.
    func clearCompletedTrackCalls() async {
        clearAuthRejection()
        await searches.clearCompleted()
        await streams.clearCompleted()
    }

    // MARK: Constants and URL helpers

    static let bitChordAuthUnsupportedReason =
        "This add-on requires app verification unavailable on iOS. Ask the provider for an iOS-compatible link."

    /// HTTP can combine several challenges. Commas inside quoted parameter
    /// values (including escaped quotes) do not start another challenge.
    private static func requiresAppVerification(_ header: String) -> Bool {
        func isBitChord(_ field: Substring) -> Bool {
            let value = field.drop(while: { $0.isWhitespace })
            let scheme = value.prefix(while: { !$0.isWhitespace })
            guard scheme.lowercased() == "bitchord" else { return false }
            return value.dropFirst(scheme.count).first(where: { !$0.isWhitespace }) != "="
        }
        var start = header.startIndex
        var quoted = false
        var escaped = false
        for index in header.indices {
            let character = header[index]
            if escaped { escaped = false }
            else if quoted && character == "\\" { escaped = true }
            else if character == "\"" { quoted.toggle() }
            else if !quoted && character == "," {
                if isBitChord(header[start..<index]) { return true }
                start = header.index(after: index)
            }
        }
        return isBitChord(header[start...])
    }

    /// Translates an unexpected non-2xx HTTP status into a specific ``AddonError``.
    static func httpError(status: Int, response: HTTPURLResponse?) -> AddonError {
        if status == 429 { return .rateLimited }
        if status == 401 {
            if let challenges = response?.value(forHTTPHeaderField: "WWW-Authenticate"),
               requiresAppVerification(challenges) {
                return .verificationRequired
            }
            return .rejected("HTTP 401 — Unauthorized")
        }
        if status >= 500 {
            return .unavailable("HTTP \(status)")
        }
        return .rejected("HTTP \(status)")
    }

    static let tierLossless = "LOSSLESS"
    static let tierHigh = "HIGH"
    static let tierLow = "LOW"

    private static let qualityKey = "quality"
    private static let atmosKey = "atmos"
    private static let atmosAuto = "auto"
    private static let addonMaxWords = ["master", "studio", "max", "ultra"]
    private static let lossyOrLowHints = ["mp3", "aac", "opus", "ogg", "320", "256", "128", "96", "64", "low", "normal", "standard"]
    private static let losslessWords = ["lossless", "flac", "alac", "hifi", "wav", "16-bit", "16bit", "best"]
    private static let highWords = ["high", "320", "normal", "standard"]
    private static let lowWords = ["low", "96", "128", "min"]

    /// How long a manifest is trusted. The spec's update story is "just update your server", so not
    /// for the session; ten minutes picks up a new settings schema within one sitting.
    static let manifestTTL: TimeInterval = 10 * 60
    /// Whether a catalogue holds a recording doesn't turn over minute to minute.
    static let searchTTL: TimeInterval = 10 * 60
    /// Short, because a stream URL's expiry is not ours to set; covers the two candidates one match
    /// tries in turn and the second look moments later.
    static let streamTTL: TimeInterval = 5 * 60
    private static let maxRetries = 2
    private static let searchRetryLimit: TimeInterval = 1
    fileprivate static let defaultCooldown: TimeInterval = 30
    fileprivate static let backoffBase: TimeInterval = 0.5
    private static let backoffCap: TimeInterval = 8
    /// A ceiling on the whole call: a server dribbling a byte at a time never trips an idle timeout.
    /// The spec asks addons to answer search in under 5 s and streams in under 3.
    static let callTimeout: TimeInterval = 20
    /// An ordinary word: a probe that usually comes back full proves more than one that can't.
    private static let probeQuery = "music"

    /// A base URL from whatever was pasted. `https://host/` and `https://host/manifest.json` are
    /// both what people copy; any `.json` filename comes off (a manifest served as `addon.json`
    /// gives the same base), and a token-bearing path is otherwise left intact.
    static func normalizeBase(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingTrailing("/")
        let lastSegment = trimmed.afterLast("/", missing: "")
        if lastSegment.lowercased().hasSuffix(".json"), trimmed.contains("://") {
            return String(trimmed.dropLast(lastSegment.count)).trimmingTrailing("/")
        }
        return trimmed
    }

    static func manifestURL(_ base: String) -> URL {
        URL(string: base + "/manifest.json") ?? URL(string: "about:blank")!
    }

    /// An addon URL with its path hidden, for logging. The protocol puts a user's private token in
    /// the path, so the path is what a log line must not carry; the host is kept for traceability.
    static func redact(_ url: String) -> String {
        guard let parsed = URL(string: url), let scheme = parsed.scheme, let host = parsed.host(), !host.isEmpty else {
            return "***"
        }
        return "\(scheme)://\(host)/***"
    }

    private static func describe(_ params: [(String, String)]) -> String {
        params.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
    }

    /// RFC 3986 unreserved plus the sub-delims OkHttp leaves alone in a path segment; `/`, `?` and
    /// `#` are encoded.
    private static let segmentAllowed: CharacterSet = {
        var set = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        set.insert(charactersIn: "!$&'()*+,;=:@")
        return set
    }()

    private static let queryAllowed = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"
    )

    private static func queryEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? value
    }
}

/// Runs `operation`, failing with `URLError(.timedOut)` if it hasn't finished within `seconds`.
func withDeadline<T: Sendable>(_ seconds: TimeInterval, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw URLError(.timedOut)
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw URLError(.timedOut) }
        return first
    }
}
