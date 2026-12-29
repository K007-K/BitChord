// Selects a Karaoke graph from current headroom and separate, versioned speed measurements.
import Automix
import BitChordCore
import Foundation
import Observation
import os

@MainActor @Observable
final class KaraokeSafety {
    private static let verdictKey = "karaoke.deviceBenchmark"
    private let revision: String
    private var measured: [String: Bool] = [:]
    private var preferLight = false
    private var pressureUntil: ContinuousClock.Instant?

    init() {
        let info = ProcessInfo.processInfo
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        revision = "2-\(build)-\(KaraokeModel.modelRevision)-\(info.physicalMemory)-\(info.processorCount)"
        if let stored = UserDefaults.standard.dictionary(forKey: Self.verdictKey),
           stored["revision"] as? String == revision,
           let results = stored["modes"] as? [String: Bool] {
            measured = results
        }
    }

    static var hot: Bool {
        let state = ProcessInfo.processInfo.thermalState
        return state == .serious || state == .critical
    }

    private var headroom: UInt64 {
        #if targetEnvironment(simulator)
        // A simulator shares the Mac's memory budget, not the simulated phone's.
        return .max
        #else
        return UInt64(os_proc_available_memory())
        #endif
    }

    private var canUseStems: Bool {
        let info = ProcessInfo.processInfo
        return !preferLight && measured[KaraokeMode.stems.rawValue] != false &&
            info.physicalMemory >= 5_000_000_000 && info.processorCount >= 4
    }

    var tooSlow: Bool { !canUseStems && measured[KaraokeMode.vocals.rawValue] == false }

    var preferredMode: KaraokeMode {
        guard canUseStems, headroom >= 1_200_000_000,
              !ProcessInfo.processInfo.isLowPowerModeEnabled else { return .vocals }
        return .stems
    }

    /// A request for vocals never opts in to the optional four-stem download.
    func startFailure(for mode: KaraokeMode) -> String? {
        let reason: String?
        if Self.hot { reason = "karaoke_hot" }
        else if let pressureUntil, pressureUntil > .now { reason = "karaoke_recovering" }
        else if headroom < (mode == .stems ? 1_200_000_000 : 512_000_000) { reason = "karaoke_memory" }
        else if measured[mode.rawValue] == false { reason = "karaoke_setting_unsupported" }
        else { reason = nil }
        if let reason {
            TrackLog.w("Karaoke", "Startup refused (\(mode.rawValue)): \(reason), \(memoryDescription)")
        }
        return reason
    }

    /// Recalculate on every retry. Headroom can recover before the pressure guard expires.
    func notice(for key: String) -> QueueNotice {
        if key == "karaoke_recovering", let pressureUntil {
            let remaining = ContinuousClock.now.duration(to: pressureUntil).components
            let seconds = max(1, remaining.seconds + (remaining.attoseconds > 0 ? 1 : 0))
            let message = String(format: L10n.tr(key), locale: LanguageBundle.locale, seconds)
            return QueueNotice(message: message, symbol: "timer")
        }
        return QueueNotice(message: L10n.tr(key), symbol: "mic.slash")
    }

    var memoryDescription: String {
        let bytes = headroom
        return bytes == .max ? "simulator" : "\(bytes / 1_000_000) MB available"
    }

    func pressure(during mode: KaraokeMode) {
        // Do not initialize another graph during a warning. Prefer vocals on the next request.
        if mode == .stems { preferLight = true }
        pressureUntil = .now.advanced(by: .seconds(15))
        TrackLog.w("Karaoke", "Runtime memory pressure (\(mode.rawValue)), \(memoryDescription)")
    }

    /// Measure a full window only. Background throttling, heat and Low Power Mode must
    /// never permanently exclude a device. Check subsequent windows for real stalls.
    func accepts(mode: KaraokeMode, window: KaraokeWindow, step: Double,
                 elapsed: Duration, canMeasure: Bool) -> Bool {
        guard window.end - window.start >= KaraokeModel.segmentSeconds * 0.9 else { return true }
        if let capable = measured[mode.rawValue] { return capable && elapsed < .seconds(step) }
        let fast = elapsed <= .seconds(step / 1.8)
        TrackLog.d("Karaoke", "\(mode.rawValue) window took \(elapsed), 1.8x target met: \(fast)")
        if canMeasure {
            measured[mode.rawValue] = fast
            UserDefaults.standard.set(["revision": revision, "modes": measured], forKey: Self.verdictKey)
        }
        return fast
    }
}
