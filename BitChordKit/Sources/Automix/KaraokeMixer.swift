// Publishes SCNet windows to a preallocated, nonblocking stereo mixer on each playback deck.
import AudioDSP
import AutomixAnalyzer
import Foundation
import os

public struct KaraokeWindow: Sendable {
    public let start: Double
    enum Content: Sendable {
        case stems([UInt16])
        case vocals([UInt8])
    }
    let content: Content
    private var sampleCount: Int {
        switch content {
        case .stems(let pcm): pcm.count / 8 // Four binary16 stems per stereo channel.
        case .vocals(let shares): shares.count / (2 * KaraokeModel.bins * 4) * 1024
        }
    }
    public var end: Double { start + Double(sampleCount) / 44_100 }
}

public struct KaraokeMix: Sendable, Equatable {
    public var drums: Float = 1
    public var bass: Float = 1
    public var instruments: Float = 1
    public var vocals: Float = 0.2

    public init() {}

    fileprivate var levels: SIMD4<Float> {
        func clamp(_ value: Float) -> Float { value.isFinite ? min(1, max(0, value)) : 1 }
        return SIMD4(clamp(drums), clamp(bass), clamp(instruments), clamp(vocals))
    }
}

public final class KaraokeMixer: @unchecked Sendable {
    private struct State {
        var item: String?
        var windows: [KaraokeWindow] = []
        var levels = SIMD4<Float>(repeating: 1)
        var delay = 0.0
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let mixer = bc_stem_create()
    // Used exclusively by the serialized render callbacks.
    private var playing: String?
    private var expected: Int64?
    private var levels = SIMD4<Float>(repeating: 1)
    private var active = false

    public init() {}
    deinit { bc_stem_destroy(mixer) }

    public func publish(item: String?, windows: [KaraokeWindow], mix: KaraokeMix) {
        state.withLock {
            if $0.item != item { $0.delay = 0 }
            $0.item = item
            $0.windows = windows
            $0.levels = mix.levels
        }
    }

    public func targets(_ item: String) -> Bool { state.withLock { $0.item == item } }
    public var latency: Double { state.withLock { $0.delay } }

    public func begin(item: String) {
        playing = item
        reset()
    }

    public func reset() {
        expected = nil
        active = false
        _ = state.withLockIfAvailable { $0.delay = 0 }
    }

    public func render(_ audio: DSPChannels, rate: Double, position: Int64?, end: Int64?) {
        guard let mixer, let playing, audio.frameCount > 0 else { return }
        guard audio.channelCount == 2, rate.isFinite, rate > 0, let start = position ?? expected else {
            if active { reset() }
            return
        }
        let finish = end.flatMap { $0 > start ? $0 : nil } ?? start + Int64(audio.frameCount)
        let step = Double(finish - start) / Double(audio.frameCount) / rate
        let offset = Double(start) / rate
        let discontinuity = expected.map { abs(start - $0) > 2 } ?? true
        expected = finish

        // On contention keep the same delay and let the dry signal through. Never block
        // the tap, retain an evicted window or free megabytes of audio data on this thread.
        let rendered: Void? = state.withLockIfAvailable { control in
            guard control.item == playing else {
                // A normal mic stop can finish the ramp on this deck. Never
                // splice audio from before a seek or a different item.
                if active && !discontinuity {
                    active = process(audio, 0, audio.frameCount, rate, offset, step, nil, enabled: false) > 0
                } else {
                    active = false
                }
                control.delay = 0
                return
            }
            if !active || discontinuity { bc_stem_reset(self.mixer) }
            active = true
            levels = control.levels
            var index = 0
            while index < audio.frameCount {
                let count = min(1024, audio.frameCount - index)
                let time = offset + Double(index) * step
                let centre = time - 1536 * step
                // Overlapping windows switch 250 ms into the newer segment.
                let window = control.windows.last { $0.start + 0.25 <= centre && centre < $0.end }
                    ?? control.windows.first { $0.start <= centre && centre < $0.end }
                control.delay = step * process(audio, index, count, rate, time, step, window)
                index += count
            }
        }
        if rendered == nil && active {
            if discontinuity { bc_stem_reset(mixer) }
            _ = process(audio, 0, audio.frameCount, rate, offset, step, nil)
        }
    }

    private func process(_ audio: DSPChannels, _ index: Int, _ count: Int, _ rate: Double,
                         _ time: Double, _ step: Double, _ window: KaraokeWindow?, enabled: Bool = true) -> Double {
        withUnsafeBytes(of: levels) { raw in
            let gains = raw.bindMemory(to: Float.self).baseAddress
            let left = audio.base(of: 0) + index * audio.stride
            let right = audio.base(of: 1) + index * audio.stride
            guard let window else {
                return bc_stem_process(mixer, left, right, Int32(audio.stride), Int32(count), rate, time,
                                       step, nil, 0, nil, 0, gains, enabled)
            }
            let start = time - window.start
            switch window.content {
            case .stems(let pcm):
                return bc_stem_process(mixer, left, right, Int32(audio.stride), Int32(count), rate,
                                       start, step, nil, 0, pcm, Int32(pcm.count / 8), gains, enabled)
            case .vocals(let shares):
                let frames = shares.count / (2 * KaraokeModel.bins * 4)
                return bc_stem_process(mixer, left, right, Int32(audio.stride), Int32(count), rate, start,
                                       step, shares, Int32(frames), nil, 0, gains, enabled)
            }
        }
    }
}
