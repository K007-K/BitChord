// Records playback context and foreground main-queue delays in opt-in diagnostic builds.
import BitChordCore
import Foundation
import UIKit

@MainActor
final class PlaybackDiagnostics {
    private var probe: MainQueueProbe?
    private var context: ChangeTracker?
    private var memoryObserver: NSObjectProtocol?

    func configure(_ app: AppModel, active: Bool) {
        guard DiagnosticLog.playbackTracing else { return }
        if !DiagnosticLog.shared.isEnabled {
            probe = nil
            context?.cancel()
            context = nil
            if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
            memoryObserver = nil
            return
        }
        if memoryObserver == nil {
            memoryObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
            ) { _ in
                DiagnosticLog.shared.record(.warning, category: "Responsiveness", track: nil,
                                            message: "iOS memory warning")
            }
        }
        guard active else {
            probe = nil
            context?.cancel()
            context = nil
            return
        }
        guard probe == nil else { return }
        context = ChangeTracker.track({ [weak app] in
            guard let app else { return "" }
            let session = app.currentLyrics.session
            return "playing=\(app.player.isPlaying) buffering=\(app.player.isBuffering) "
                + "lyrics=\(session.source?.rawValue ?? "none") selected=\(session.selectedSource?.rawValue ?? "auto") "
                + "rows=\(session.lines?.count ?? 0) checked=\(session.isChecked)"
        }) { state in
            DiagnosticLog.shared.record(.info, category: "Responsiveness", track: nil, message: state)
        }
        probe = MainQueueProbe()
    }

    deinit {
        if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
    }
}

/// Mutable state is confined to the timer's serial queue. One outstanding callback at most.
/// The first warning must reach the file even if the user force-quits before recovery.
private final class MainQueueProbe: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.music.bitchord.main-probe", qos: .utility)
    private let timer: DispatchSourceTimer
    private var pending: DispatchTime?
    private var warned = false

    init() {
        timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(500), leeway: .milliseconds(75))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
    }

    deinit { timer.cancel() }

    private func tick() {
        let now = DispatchTime.now()
        if let pending {
            let delay = (now.uptimeNanoseconds - pending.uptimeNanoseconds) / 1_000_000
            if !warned, delay >= 1_000 {
                warned = true
                DiagnosticLog.shared.record(.warning, category: "Responsiveness", track: nil,
                                            message: "main queue pending at least \(delay)ms")
            }
            return
        }
        pending = now
        DispatchQueue.main.async { [weak self, queue] in
            let delay = (DispatchTime.now().uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000
            queue.async { [weak self] in
                guard let self else { return }
                if self.warned || delay >= 1_000 {
                    DiagnosticLog.shared.record(.info, category: "Responsiveness", track: nil,
                                                message: "main queue responded after \(delay)ms")
                }
                self.pending = nil
                self.warned = false
            }
        }
    }
}
