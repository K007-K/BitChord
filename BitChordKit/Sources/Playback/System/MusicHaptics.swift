// Connect the current audio rendition to Apple's Music Haptics without driving the vibration motor ourselves.
#if os(iOS)
import AudioCache
import AVFoundation
import BitChordCore
import MediaAccessibility
import Observation

@available(iOS 18.0, *)
@MainActor @Observable
public final class MusicHaptics {
    public enum Status: Equatable {
        case inactive, checking, unidentified, unavailable, ready, playing
    }

    public private(set) var status: Status = .inactive
    public private(set) var systemEnabled = false
    public private(set) var appEnabled = false
    public var isActive: Bool { systemEnabled && appEnabled }

    var hasPublishedRecording: Bool { isActive && audioPlaying && matchedCode != nil }

    public typealias CatalogLookup = @Sendable (String, String, String, Double) async -> String?
    @ObservationIgnored private var catalog: CatalogLookup?
    @ObservationIgnored private var audioPlaying = false
    @ObservationIgnored private var matchedCode: String?
    @ObservationIgnored private weak var entry: DeckEntry?
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var activation: [NSObjectProtocol] = []
    @ObservationIgnored private var settle: Task<Void, Never>?
    @ObservationIgnored private var availability: Task<Void, Never>?
    @ObservationIgnored private var lastCheck: ContinuousClock.Instant?
    @ObservationIgnored private var playback: NSCopying?
    @ObservationIgnored private let republish: () -> Void

    init(republish: @escaping () -> Void) {
        self.republish = republish
        let active = MAMusicHapticsManager.activeStatusDidChangeNotification
        let enabled = MAMusicHaptics.enabledStatusDidChangeNotification
        for name in Set([active, enabled]) {
            let reason = name == active ? "notification" : "enabledNotification"
            activation.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh(reason: reason) }
            })
        }
        systemEnabled = MAMusicHapticsManager.shared.isActive
    }

    deinit {
        lookup?.cancel()
        settle?.cancel()
        availability?.cancel()
        for token in activation { NotificationCenter.default.removeObserver(token) }
        if let playback { MAMusicHapticsManager.shared.removeStatusObserver(playback) }
    }

    public func configure(enabled: Bool, allowLookup: Bool, lookup: @escaping CatalogLookup) {
        let changed = appEnabled != enabled || (catalog != nil) != allowLookup
        appEnabled = enabled
        catalog = allowLookup ? lookup : nil
        refresh(reason: "preferences", force: changed)
    }

    public func refresh(reason: String = "foreground") {
        refresh(reason: reason, force: false)
        // A notification can precede the settled value. Bound the work to a short
        // window, including when Settings stays visible across an app switch.
        settle?.cancel()
        settle = Task { [weak self] in
            do {
                for delay in [250, 1_000] {
                    try await Task.sleep(for: .milliseconds(delay))
                    self?.refresh(reason: "\(reason).settled", force: false)
                }
                guard let self, self.isActive, self.status == .unavailable else { return }
                self.checkAvailability(reason: reason)
            } catch is CancellationError {
                return
            } catch {
                TrackLog.w("MusicHaptics", "Settings refresh failed", error: error)
            }
        }
    }

    private func refresh(reason: String, force: Bool) {
        let active = MAMusicHapticsManager.shared.isActive
        TrackLog.i("MusicHaptics", "Music Haptics \(reason) system=\(active) previous=\(systemEnabled) app=\(appEnabled) status=\(status) published=\(hasPublishedRecording)")
        guard force || active != systemEnabled else { return }
        systemEnabled = active
        observe(entry)
        republish()
    }

    /// Deck identity changes on a retry, quality upgrade or crossfade, even for the same queue slot.
    /// Keep the match through pauses, but only publish it for audible music. A
    /// separate artwork player may be running while the music deck is parked.
    func update(_ current: DeckEntry?, playing: Bool) -> String? {
        audioPlaying = playing && current != nil
        if entry !== current || (current == nil && status != .inactive) { observe(current) }
        if !audioPlaying, status == .playing { status = .ready }
        return hasPublishedRecording ? matchedCode : nil
    }

    private func observe(_ current: DeckEntry?) {
        availability?.cancel()
        availability = nil
        lastCheck = nil
        revision &+= 1
        lookup?.cancel()
        lookup = nil
        if let playback {
            MAMusicHapticsManager.shared.removeStatusObserver(playback)
            self.playback = nil
        }
        matchedCode = nil
        entry = current
        guard isActive, let current else {
            status = .inactive
            return
        }
        status = .checking
        let generation = revision
        let asset = current.asset
        let track = current.item.trackID
        let declared = current.isrc
        if let declared { listen(for: declared, generation: generation) }
        lookup = Task { [weak self, weak current, catalog] in
            var code = declared
            var source = "stream"
            if code == nil, asset.url.isFileURL {
                code = await Self.localCode(asset)
                source = "file"
            } else if code == nil {
                var metadata = await AudioStreamCache.hapticMetadata(of: asset)
                // The cache learns its origin on the first persisted read. A new item may
                // also have no measured duration yet. Do not resolve songs skipped quickly.
                if metadata.code == nil, metadata.match == nil, catalog != nil, metadata.origin == nil || metadata.origin == .youtube {
                    do {
                        for attempt in 0..<5 {
                            try await Task.sleep(for: .milliseconds(attempt == 0 ? 800 : 500))
                            guard self?.revision == generation, let current else { return }
                            metadata = await AudioStreamCache.hapticMetadata(of: asset)
                            if metadata.code != nil || metadata.match != nil || (metadata.origin != nil &&
                                (metadata.origin != .youtube || current.decodedDuration != nil)) { break }
                        }
                    } catch is CancellationError {
                        return
                    } catch {
                        TrackLog.w("MusicHaptics", "Music Haptics metadata wait failed", error: error, about: track)
                    }
                }
                code = metadata.code
                source = metadata.origin == .youtube ? "youtube" : "cache"
                if code == nil, metadata.origin == .youtube, let catalog,
                   !Task.isCancelled, self?.revision == generation, let current {
                    let item = current.item
                    if !item.isVideoOrigin, let match = metadata.match {
                        code = match
                        source = "cachedMatch"
                    } else if !item.isVideoOrigin, let album = item.album, !album.isEmpty,
                              let seconds = current.decodedDuration {
                        source = "catalog"
                        code = await catalog(item.title, item.artist, album, seconds)
                        if let match = ResolvedStream.recordingCode(code), let version = metadata.generation,
                           !Task.isCancelled, self?.revision == generation {
                            await AudioStreamCache.rememberHapticMatch(match, for: asset, generation: version)
                        }
                    } else {
                        TrackLog.i("MusicHaptics", "Lookup skipped video=\(item.isVideoOrigin) album=\(item.album?.isEmpty == false) duration=\(current.decodedDuration != nil)", about: track)
                    }
                }
            }
            guard !Task.isCancelled, self?.revision == generation, let current, self?.entry === current else { return }
            guard let code = ResolvedStream.recordingCode(code) else {
                self?.status = .unidentified
                TrackLog.i("MusicHaptics", "Music Haptics source=\(source) identifier=missing", about: track)
                return
            }
            if self?.matchedCode != code {
                self?.listen(for: code, generation: generation)
                self?.republish()
            }
            TrackLog.i("MusicHaptics", "Music Haptics source=\(source) identifier=present", about: track)
            self?.checkAvailability(reason: "match")
        }
    }

    private func checkAvailability(reason: String) {
        guard let code = matchedCode, availability == nil, status != .playing else { return }
        if let lastCheck, lastCheck.duration(to: .now) < .seconds(1) { return }
        let generation = revision
        lastCheck = .now
        availability = Task { [weak self] in
            let available = await MAMusicHapticsManager.shared.isHapticTrackAvailable(forMediaMatching: code)
            guard let self, self.revision == generation, !Task.isCancelled else { return }
            self.availability = nil
            TrackLog.i("MusicHaptics", "Music Haptics availability=\(available) reason=\(reason)", about: self.entry?.item.trackID)
            // The live observer can report playback before this query returns.
            if self.status != .playing { self.status = available ? .ready : .unavailable }
        }
    }

    private func listen(for code: String, generation: Int) {
        matchedCode = code
        playback = MAMusicHapticsManager.shared.addStatusObserver { [weak self] recording, playing in
            guard recording == code else { return }
            Task { @MainActor in
                guard let self, self.revision == generation else { return }
                TrackLog.i("MusicHaptics", "Music Haptics callback playing=\(playing)", about: self.entry?.item.trackID)
                if playing && self.audioPlaying {
                    if self.status != .playing {
                        self.status = .playing
                        self.republish()
                    }
                } else if self.status == .playing { self.status = .ready }
            }
        }
    }

    private static func localCode(_ asset: AVURLAsset) async -> String? {
        do {
            for tag in try await asset.load(.metadata) {
                try Task.checkCancellation()
                let key = (tag.key as? String)?.uppercased()
                guard tag.identifier == .id3MetadataInternationalStandardRecordingCode ||
                      key == "ISRC" || key == "TSRC" else { continue }
                if let code = ResolvedStream.recordingCode(try await tag.load(.stringValue)) { return code }
            }
        } catch is CancellationError {
            return nil
        } catch {
            TrackLog.d("MusicHaptics", "Recording metadata unavailable (\((error as NSError).code))")
        }
        return nil
    }
}
#endif
