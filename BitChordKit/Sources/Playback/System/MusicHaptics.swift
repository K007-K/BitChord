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
    @ObservationIgnored private var keepOnUpgrade = true
    @ObservationIgnored private var usingPreviousMatch = false
    @ObservationIgnored private weak var entry: DeckEntry?
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var activation: [NSObjectProtocol] = []
    @ObservationIgnored private var settle: Task<Void, Never>?
    @ObservationIgnored private var availability: Task<Void, Never>?
    @ObservationIgnored private var checkCount = 0
    @ObservationIgnored private var waitingForDuration = false
    @ObservationIgnored private var observedAt = ContinuousClock.now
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

    public func configure(enabled: Bool, allowLookup: Bool, keepOnUpgrade: Bool = true, lookup: @escaping CatalogLookup) {
        let changed = appEnabled != enabled || (catalog != nil) != allowLookup || (usingPreviousMatch && !keepOnUpgrade)
        self.keepOnUpgrade = keepOnUpgrade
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

    /// The outgoing deck is retired before the next Now Playing update. Move the live
    /// observation at commit only, without assigning an inferred ISRC to the new stream.
    func handoff(from outgoing: DeckEntry, to incoming: DeckEntry) {
        guard isActive, keepOnUpgrade, entry === outgoing, matchedCode != nil,
              status == .playing || status == .ready,
              outgoing.streamOrigin == .youtube, incoming.streamOrigin == .addon,
              incoming.isrc == nil, !outgoing.item.isVideoOrigin, !incoming.item.isVideoOrigin,
              let old = outgoing.item.song, let new = incoming.item.song,
              old.id == new.id, !old.videoId.isEmpty, old.videoId == new.videoId,
              let before = outgoing.decodedDuration, let after = incoming.decodedDuration,
              abs(before - after) <= 1 else { return }
        entry = incoming
        usingPreviousMatch = true
        TrackLog.i("MusicHaptics", "Kept confirmed recording on quality upgrade", about: new.videoId)
    }

    /// Deck identity changes on a retry, quality upgrade or crossfade, even for the same queue slot.
    /// Keep the match through pauses, but only publish it for audible music. A
    /// separate artwork player may be running while the music deck is parked.
    func update(_ current: DeckEntry?, playing: Bool) -> String? {
        let wasPlaying = audioPlaying
        audioPlaying = playing && current != nil
        if entry !== current || (current == nil && status != .inactive) {
            observe(current)
        } else if waitingForDuration, current?.decodedDuration != nil {
            // Restored paused items may only report a duration after playback starts.
            observe(current)
        } else if audioPlaying != wasPlaying, isActive, let current {
            if !audioPlaying, status == .playing { status = .ready }
            TrackLog.i("MusicHaptics", "Music Haptics audioPlaying=\(audioPlaying) status=\(status) afterMs=\(elapsedMs)", about: current.item.trackID)
            if audioPlaying { checkAvailability() }
        }
        return hasPublishedRecording ? matchedCode : nil
    }

    private var elapsedMs: Int64 {
        TrackLog.ms(since: observedAt)
    }

    private func observe(_ current: DeckEntry?) {
        availability?.cancel()
        availability = nil
        checkCount = 0
        waitingForDuration = false
        revision &+= 1
        lookup?.cancel()
        lookup = nil
        if let playback {
            MAMusicHapticsManager.shared.removeStatusObserver(playback)
            self.playback = nil
        }
        matchedCode = nil
        usingPreviousMatch = false
        entry = current
        guard isActive, let current else {
            status = .inactive
            return
        }
        observedAt = .now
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
                // Let fast skips settle before a catalogue request. A supplied identifier
                // or an existing match needs no delay. Keep the same total metadata budget.
                if metadata.code == nil, metadata.match == nil, catalog != nil, metadata.origin == nil || metadata.origin == .youtube {
                    do {
                        for delay in [200, 300, 500, 800, 1_000] {
                            try await Task.sleep(for: .milliseconds(delay))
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
                guard !Task.isCancelled, self?.revision == generation, let current else { return }
                // A whole copy from disk has no resolved stream, only cache provenance.
                if current.streamOrigin == nil { current.streamOrigin = metadata.origin }
                code = metadata.code
                source = metadata.origin == .youtube ? "youtube" : "cache"
                if code == nil, metadata.origin == .youtube, let catalog {
                    let item = current.item
                    let duration = current.decodedDuration
                    if !item.isVideoOrigin, let match = metadata.match {
                        code = match
                        source = "cachedMatch"
                    } else if !item.isVideoOrigin, let seconds = duration {
                        let album = item.album ?? ""
                        source = album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "catalogNoAlbum" : "catalog"
                        let result = await catalog(item.title, item.artist, album, seconds)
                        guard !Task.isCancelled, self?.revision == generation else { return }
                        // A replacement may have supplied a real code during the search.
                        let latest = await AudioStreamCache.hapticMetadata(of: asset)
                        if let supplied = latest.code {
                            source = "cache"
                            code = supplied
                        } else if let version = metadata.generation, latest.generation == version,
                                  latest.origin == .youtube, let match = ResolvedStream.recordingCode(result),
                                  !Task.isCancelled, self?.revision == generation {
                            code = match
                            await AudioStreamCache.rememberHapticMatch(match, for: asset, generation: version)
                        }
                    } else {
                        self?.waitingForDuration = !item.isVideoOrigin && duration == nil
                        TrackLog.i("MusicHaptics", "Lookup skipped video=\(item.isVideoOrigin) album=\(item.album?.isEmpty == false) duration=\(duration != nil)", about: track)
                    }
                }
            }
            guard !Task.isCancelled, let self, self.revision == generation, let current, self.entry === current else { return }
            guard let code = ResolvedStream.recordingCode(code) else {
                self.status = .unidentified
                TrackLog.i("MusicHaptics", "Music Haptics source=\(source) identifier=missing afterMs=\(self.elapsedMs)", about: track)
                return
            }
            if self.matchedCode != code {
                self.listen(for: code, generation: generation)
                self.republish()
            }
            TrackLog.i("MusicHaptics", "Music Haptics source=\(source) identifier=present afterMs=\(self.elapsedMs)", about: track)
            self.checkAvailability()
        }
    }

    /// The first availability answer can precede haptic playback. Keep observing
    /// after the last check, but never poll indefinitely or reset a positive result.
    private func checkAvailability() {
        guard let code = matchedCode, availability == nil, status == .checking else { return }
        let generation = revision
        availability = Task { [weak self] in
            defer {
                if let self, self.revision == generation { self.availability = nil }
            }
            do {
                let delays = [0, 2, 8]
                while let attempt = self?.checkCount, attempt < delays.count {
                    if attempt > 0 {
                        try await Task.sleep(for: .seconds(delays[attempt]))
                        guard self?.audioPlaying == true else { return }
                    }
                    try Task.checkCancellation()
                    let available = await MAMusicHapticsManager.shared.isHapticTrackAvailable(forMediaMatching: code)
                    guard let self, !Task.isCancelled, self.revision == generation, self.status == .checking else { return }
                    self.checkCount += 1
                    TrackLog.i("MusicHaptics", "Music Haptics availability=\(available) attempt=\(self.checkCount) afterMs=\(self.elapsedMs)", about: self.entry?.item.trackID)
                    if available {
                        self.status = .ready
                        return
                    }
                    if self.checkCount == delays.count {
                        self.status = .unavailable
                        return
                    }
                    guard self.audioPlaying else { return }
                }
            } catch is CancellationError {
                return
            } catch {
                TrackLog.w("MusicHaptics", "Availability retry interrupted", error: error, about: self?.entry?.item.trackID)
            }
        }
    }

    private func listen(for code: String, generation: Int) {
        matchedCode = code
        playback = MAMusicHapticsManager.shared.addStatusObserver { [weak self] recording, playing in
            guard recording == code else { return }
            Task { @MainActor in
                guard let self, self.revision == generation else { return }
                TrackLog.i("MusicHaptics", "Music Haptics callback playing=\(playing) audioPlaying=\(self.audioPlaying) afterMs=\(self.elapsedMs)", about: self.entry?.item.trackID)
                if playing {
                    self.availability?.cancel()
                    guard self.audioPlaying else {
                        self.status = .ready
                        return
                    }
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
