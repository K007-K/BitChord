// Coordinates adaptive Karaoke look-ahead with the exact asset playing on the current deck.
import AudioCache
import Automix
import BitChordCore
import Foundation
import Observation
import Playback
import UIKit
import os

extension AppModel {
    @discardableResult
    func startKaraoke(mode: KaraokeMode, mix: KaraokeMix = KaraokeMix()) -> Bool {
        guard settings.karaokeFeature else { return false }
        if let current = player.karaoke {
            current.mix = mix
            return true
        }
        guard let session = KaraokePlayback(player: player, renditions: automixRenditions,
                                           model: karaokeModel, mode: mode, mix: mix) else { return false }
        player.karaoke = session
        session.start()
        return true
    }
}

@MainActor @Observable
final class KaraokePlayback {
    private static let log = Logger(subsystem: "com.music.bitchord", category: "Karaoke")
    private static let step = 7.3
    private weak var player: PlayerController?
    private let renditions: AudioCacheRenditions?
    private let model: KaraokeModel
    private let itemID: String
    private let asset: URL
    private let local: URL?
    private let key: AudioCacheKey?
    private var windows: [Int: KaraokeWindow] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var pending: (start: Double, pass: KaraokePass)?
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var pressure: DispatchSourceMemoryPressure?
    private(set) var mode: KaraokeMode
    private(set) var delayMs = 0
    private(set) var ready = false
    var mix: KaraokeMix { didSet { publish() } }

    fileprivate init?(player: PlayerController, renditions: AudioCacheRenditions?,
                      model: KaraokeModel, mode: KaraokeMode, mix: KaraokeMix) {
        let engine = player.engine
        guard !player.settings.pureAudio, !player.isInParty, !engine.isTransitioning,
              let item = engine.currentItem, let asset = engine.currentAssetURL,
              engine.signalPath == .processed || engine.signalPath == .bitTransparent,
              (engine.stats?.channels ?? 2) == 2, !player.processors.isEmpty else { return nil }
        let key = AudioStreamCache.key(from: asset)
        var file = asset.isFileURL ? asset : nil
        if let song = item.song, key == .youtube(videoId: song.videoId, rendition: "download"),
           let saved = player.sources.savedFile(song), saved.isYouTubeOrigin {
            file = saved.url
        }
        guard file != nil || (key != nil && renditions != nil) else { return nil }
        self.player = player
        self.model = model
        self.mode = mode
        self.renditions = renditions
        self.mix = mix
        self.asset = asset
        self.itemID = item.id
        self.local = file
        self.key = key
    }

    fileprivate func start() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let player = self.player, player.karaoke === self else { return }
                player.karaokeSafety.pressure(during: self.mode)
                self.fail("karaoke_pressure")
            }
        }
        pressure = source
        source.resume()
        // Keep clock compensation responsive even while inference occupies the model actor.
        monitor = Task { [weak self] in
            do {
                while !Task.isCancelled {
                    guard let self, let player, player.karaoke === self else { return }
                    guard player.engine.currentAssetURL == asset, player.engine.currentItem?.id == itemID,
                          !player.settings.pureAudio, (player.stats?.channels ?? 2) == 2 else { return stop() }
                    if KaraokeSafety.hot { return fail("karaoke_hot") }
                    let position = player.engine.position
                    ready = windows.values.contains { $0.start <= position && position < $0.end }
                    let latency = player.processors.reduce(0.0) { max($0, $1.karaoke.latency) }
                    delayMs = Int((latency * 1_000).rounded())
                    let warming = player.isPlaying && ready && delayMs == 0
                    try await Task.sleep(for: .milliseconds(warming ? 25 : 100))
                }
            } catch is CancellationError {
                return
            } catch {
                Self.log.error("Karaoke clock stopped: \(error.localizedDescription)")
                self?.stop()
            }
        }
        task = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            do {
                await player?.karaokeRelease?.value
                try Task.checkCancellation()
                // Let any already-running Automix pass relinquish its ONNX graphs first.
                await player?.automix?.waitForCurrentAnalysis()
                try Task.checkCancellation()
                var waitingSince: ContinuousClock.Instant?
                var needsSetup = true
                var origin = 0.0
                while !Task.isCancelled, let player, player.karaoke === self {
                    if needsSetup {
                        let safety = player.karaokeSafety
                        if mode == .stems && safety.preferredMode == .vocals { mode = .vocals }
                        if let reason = safety.startFailure(for: mode) { return fail(reason) }
                        TrackLog.d("Karaoke", "Preparing \(mode.rawValue), \(safety.memoryDescription)")
                        do {
                            try await model.prepare(mode: mode) { @MainActor in
                                // A download can outlast the original memory and power check.
                                safety.preferredMode == .stems && safety.startFailure(for: .stems) == nil
                            }
                        } catch {
                            guard !Task.isCancelled else { return }
                            Self.log.error("Karaoke setup failed: \(error.localizedDescription)")
                            if mode == .stems {
                                await switchToVocals(reason: "setup failed")
                                continue
                            }
                            return fail("karaoke_setup_failed")
                        }
                        try Task.checkCancellation()
                        guard player.karaoke === self, player.settings.karaokeFeature,
                              !player.settings.pureAudio, !player.isInParty else { return stop() }
                        player.engine.standbyStereoTap = true
                        needsSetup = false
                    }
                    let position = player.engine.position
                    guard position.isFinite, position >= 0 else { stop(); return }
                    // Starting near the end of a track-aligned segment can leave only a
                    // fraction of a second of separation before the next inference. On
                    // entry or an uncovered seek, spend the whole first pass ahead of us.
                    // Use requested bounds here. Decoder rounding or a short final
                    // read must not keep rescheduling the same pass while paused.
                    let covered = windows.keys.contains { i in
                        let start = origin + Double(i) * Self.step
                        return start <= position && position < start + KaraokeModel.segmentSeconds
                    }
                    if !covered {
                        if !windows.isEmpty {
                            windows.removeAll()
                            publish()
                        }
                        origin = max(0, position - 0.25)
                    }
                    let index = max(0, Int((position - origin - 0.25) / Self.step))
                    let range = index...(index + 1)
                    let retained = windows.filter { range.contains($0.key) }
                    if retained.count != windows.count {
                        windows = retained
                        publish()
                    }
                    let duration = player.duration
                    // While paused, prepare only the current position, including after a seek.
                    // A second graph pass can consume hundreds of MB for audio we may never play.
                    let next = range.first { i in
                        guard i == index || player.isPlaying else { return false }
                        // The preceding window covers the first 250 ms of the next one.
                        return self.windows[i] == nil && (i == 0 || duration <= 0 || origin + Double(i) * Self.step + 0.25 < duration)
                    }
                    if let next {
                        let start = origin + Double(next) * Self.step
                        if let url = await readableFile(start: start, duration: duration) {
                            waitingSince = nil
                            try Task.checkCancellation()
                            if KaraokeSafety.hot { return fail("karaoke_hot") }
                            let eligible = canBenchmark
                            let began = ContinuousClock.now
                            let pass = try KaraokePass()
                            pending = (start, pass)
                            defer { pending = nil }
                            let window: KaraokeWindow
                            do {
                                window = try await model.separate(file: url, from: start, pass: pass)
                            } catch is CancellationError where pass.isCancelled && !Task.isCancelled {
                                // An uncovered seek superseded this pass. Recompute from the new position.
                                continue
                            }
                            try Task.checkCancellation()
                            if pass.isCancelled { continue }
                            guard player.karaoke === self, player.engine.currentAssetURL == asset else { return stop() }
                            if KaraokeSafety.hot { return fail("karaoke_hot") }
                            let safety = player.karaokeSafety
                            guard safety.accepts(mode: mode, window: window, step: Self.step, elapsed: began.duration(to: .now),
                                                 canMeasure: eligible && canBenchmark) else {
                                if mode == .stems {
                                    await switchToVocals(reason: "below real-time margin")
                                    needsSetup = true
                                    continue
                                }
                                return fail(safety.tooSlow ? "karaoke_setting_unsupported" : "karaoke_busy")
                            }
                            let now = player.engine.position
                            guard now.isFinite else { return stop() }
                            guard now >= origin else { continue } // Sought back during inference.
                            let current = max(0, Int((now - origin - 0.25) / Self.step))
                            guard (current...current + 1).contains(next) else { continue }
                            let first = !player.processors.contains { $0.karaoke.targets(self.itemID) }
                            windows[next] = window
                            publish()
                            if first {
                                if player.engine.signalPath != .processed { player.engine.audioProcessingDidChange() }
                                guard player.engine.signalPath == .processed else { return fail("karaoke_not_on_output") }
                            }
                            continue
                        }
                    }
                    if next == index {
                        if let waitingSince {
                            if waitingSince.duration(to: .now) >= .seconds(30) {
                                Self.log.notice("No readable karaoke audio after 30 seconds")
                                return fail("karaoke_failed")
                            }
                        } else { waitingSince = .now }
                    } else { waitingSince = nil }
                    try await Task.sleep(for: .milliseconds(next == nil ? 150 : 500))
                }
            } catch is CancellationError {
                return
            } catch {
                Self.log.error("Karaoke stopped: \(error.localizedDescription)")
                fail("karaoke_failed")
            }
        }
    }

    private func switchToVocals(reason: String) async {
        TrackLog.w("Karaoke", "Switching to vocals only: \(reason)")
        windows.removeAll()
        ready = false
        mode = .vocals
        publish()
        // Never load both graphs together. The loop rechecks cancellation and headroom.
        await model.release()
    }

    private var canBenchmark: Bool {
        UIApplication.shared.applicationState == .active &&
            ProcessInfo.processInfo.thermalState == .nominal &&
            !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private func fail(_ key: String) {
        guard let player, player.karaoke === self else { return }
        TrackLog.w("Karaoke", "Stopped \(mode.rawValue): \(key)")
        stop()
        player.notice = player.karaokeSafety.notice(for: key)
    }

    /// Never substitute the cheapest Automix copy. Wait for a contiguous prefix when streaming.
    private func readableFile(start: Double, duration: Double) async -> URL? {
        if let local { return local }
        guard let key, let renditions else { return nil }
        let copies = await renditions.refresh(trackID: key.trackID)
        guard let copy = copies.first(where: { $0.key == key.rawValue }) else { return nil }
        if !copy.isComplete {
            guard duration > 0, copy.contentLength > 0,
                  Double(copy.cachedPrefix) / Double(copy.contentLength) * duration >= start + KaraokeModel.segmentSeconds + 1
            else { return nil }
        }
        return copy.fileURL
    }

    private func publish() {
        guard let player, player.karaoke === self else { return }
        let ordered = windows.sorted { $0.key < $1.key }.map(\.value)
        // A muted instruments slider from a previous four-stem session must never
        // silence the backing when the user has only a vocals control.
        var levels = mix
        if mode == .vocals { levels.instruments = 1 }
        for processor in player.processors {
            let mixer = processor.karaoke
            // During a seek keep the tap and its delay until the new masks arrive.
            if !ordered.isEmpty || mixer.targets(itemID) {
                mixer.publish(item: itemID, windows: ordered, mix: levels)
            }
        }
    }

    func didSeek(to position: Double) {
        guard let pending, !windows.values.contains(where: { $0.start <= position && position < $0.end }) else { return }
        if position < pending.start || position >= pending.start + KaraokeModel.segmentSeconds {
            pending.pass.cancel()
        }
    }

    func stop() {
        guard let player, player.karaoke === self else { return }
        pending?.pass.cancel()
        task?.cancel()
        task = nil
        pressure?.cancel()
        pressure = nil
        monitor?.cancel()
        monitor = nil
        windows.removeAll()
        for processor in player.processors {
            processor.karaoke.publish(item: nil, windows: [], mix: mix)
        }
        // A new session waits for this task before preparing. A second stop while
        // waiting has no graph of its own to release. Keep Automix paused throughout.
        if player.karaokeRelease == nil {
            player.karaokeRelease = Task { [model, weak player] in
                await model.release()
                player?.karaokeRelease = nil
            }
        }
        player.karaoke = nil
        player.engine.audioProcessingDidChange()
    }
}
