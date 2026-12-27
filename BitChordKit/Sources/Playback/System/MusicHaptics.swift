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

    public typealias CatalogLookup = @Sendable (String, String, String, Double) async -> String?
    @ObservationIgnored private var catalog: CatalogLookup?
    @ObservationIgnored private var publishedCode: String?
    @ObservationIgnored private weak var entry: DeckEntry?
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var activation: NSObjectProtocol?
    @ObservationIgnored private var playback: NSCopying?
    @ObservationIgnored private let republish: () -> Void

    init(republish: @escaping () -> Void) {
        self.republish = republish
        activation = NotificationCenter.default.addObserver(
            forName: MAMusicHapticsManager.activeStatusDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh(reason: "notification") }
        }
        systemEnabled = MAMusicHapticsManager.shared.isActive
    }

    deinit {
        lookup?.cancel()
        if let activation { NotificationCenter.default.removeObserver(activation) }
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
    }

    private func refresh(reason: String, force: Bool) {
        let active = MAMusicHapticsManager.shared.isActive
        TrackLog.i("MusicHaptics", "Music Haptics \(reason) system=\(active) previous=\(systemEnabled) app=\(appEnabled) status=\(status) published=\(publishedCode != nil)")
        guard force || active != systemEnabled else { return }
        systemEnabled = active
        observe(entry)
        republish()
    }

    /// Deck identity changes on a retry, quality upgrade or crossfade, even for the same queue slot.
    func update(_ current: DeckEntry?) -> String? {
        if entry !== current || (current == nil && status != .inactive) { observe(current) }
        return isActive ? publishedCode : nil
    }

    private func observe(_ current: DeckEntry?) {
        revision &+= 1
        lookup?.cancel()
        lookup = nil
        if let playback {
            MAMusicHapticsManager.shared.removeStatusObserver(playback)
            self.playback = nil
        }
        publishedCode = nil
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
                var metadata = await AudioStreamCache.recordingMetadata(of: asset)
                // The cache learns its origin on the first persisted read. A new item may
                // also have no measured duration yet. Do not resolve songs skipped quickly.
                if metadata.code == nil, catalog != nil, metadata.origin == nil || metadata.origin == .youtube {
                    do {
                        for attempt in 0..<5 {
                            try await Task.sleep(for: .milliseconds(attempt == 0 ? 800 : 500))
                            guard self?.revision == generation, let current else { return }
                            metadata = await AudioStreamCache.recordingMetadata(of: asset)
                            if metadata.code != nil || (metadata.origin != nil &&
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
                   !Task.isCancelled, self?.revision == generation, let current,
                   !current.item.isVideoOrigin, let album = current.item.album,
                   let seconds = current.decodedDuration {
                    source = "catalog"
                    code = await catalog(current.item.title, current.item.artist, album, seconds)
                }
            }
            guard !Task.isCancelled, self?.revision == generation, let current, self?.entry === current else { return }
            guard let code = ResolvedStream.recordingCode(code) else {
                self?.status = .unidentified
                TrackLog.i("MusicHaptics", "Music Haptics source=\(source) identifier=missing", about: track)
                return
            }
            if self?.publishedCode != code {
                self?.listen(for: code, generation: generation)
                self?.republish()
            }
            TrackLog.i("MusicHaptics", "Music Haptics source=\(source) identifier=present", about: track)
            let available = await MAMusicHapticsManager.shared.isHapticTrackAvailable(forMediaMatching: code)
            guard !Task.isCancelled, self?.revision == generation else { return }
            TrackLog.i("MusicHaptics", "Music Haptics availability=\(available)", about: track)
            if self?.status == .checking { self?.status = available ? .ready : .unavailable }
        }
    }

    private func listen(for code: String, generation: Int) {
        publishedCode = code
        playback = MAMusicHapticsManager.shared.addStatusObserver { [weak self] recording, playing in
            guard recording == code else { return }
            Task { @MainActor in
                guard let self, self.revision == generation else { return }
                TrackLog.i("MusicHaptics", "Music Haptics callback playing=\(playing)", about: self.entry?.item.trackID)
                if playing { self.status = .playing }
                else if self.status == .playing { self.status = .ready }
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
