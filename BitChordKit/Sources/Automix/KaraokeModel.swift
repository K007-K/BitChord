// Runs one Karaoke graph at a time, using bundled vocals or opt-in SCNet weights.
import AutomixAnalyzer
import CryptoKit
import Foundation
import os

public enum KaraokeMode: String, Sendable {
    case stems, vocals
}

/// One run owns one termination flag. ONNX permits SetTerminate from another thread.
/// ARC keeps the options alive until both the caller and the model have finished.
public final class KaraokePass: @unchecked Sendable {
    fileprivate let handle: OpaquePointer

    public init() throws {
        guard let handle = bc_karaoke_pass_create() else { throw KaraokeModel.Failure.unavailable }
        self.handle = handle
    }

    public func cancel() { bc_karaoke_pass_cancel(handle) }
    public var isCancelled: Bool { bc_karaoke_pass_cancelled(handle) }
    deinit { bc_karaoke_pass_destroy(handle) }
}

/// Owned and used exclusively by the model actor. No graph or tensor crosses into the audio tap.
private final class KaraokeSession {
    let mode: KaraokeMode
    private let handle: OpaquePointer

    init(url: URL, mode: KaraokeMode) throws {
        guard let handle = bc_karaoke_open(url.path, mode == .vocals) else { throw KaraokeModel.Failure.unavailable }
        self.handle = handle
        self.mode = mode
    }

    deinit { bc_karaoke_close(handle) }

    func run<T>(_ input: inout [Float], pass: KaraokePass, read: (UnsafePointer<Float>, UnsafePointer<Float>) throws -> T) throws -> T {
        try Task.checkCancellation()
        if pass.isCancelled { throw CancellationError() }
        return try input.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress, let output = bc_karaoke_run(handle, base, buffer.count, pass.handle) else {
                if pass.isCancelled { throw CancellationError() }
                throw KaraokeModel.Failure.inference
            }
            defer { bc_karaoke_clear(handle) }
            try Task.checkCancellation()
            if pass.isCancelled { throw CancellationError() }
            return try read(base, output)
        }
    }
}

/// Never call from the render callback. Prepare only after the listener requests Karaoke.
public actor KaraokeModel {
    public enum Failure: Error {
        case missingSource, invalidResponse, corruptWeights, unavailable, invalidSpectrum, inference
    }

    public static let byteCount = 26_844_182
    public static let bins = 2049
    public static let frames = 338
    public static let inputCount = 4 * bins * frames
    private static let filename = "stems_scnet_q8.onnx"
    private static let digest = "2b7ea1b451dc18a4c51d25ffbd4e4b3d4570bd9a1798425ba421f05b29abede5"
    private static let logger = Logger(subsystem: "com.music.bitchord", category: "Karaoke")
    public static var modelRevision: String { digest }
    private let source: URL?
    private nonisolated let directory: URL
    public nonisolated var isInstalled: Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: Self.filename).path)
    }
    private var session: KaraokeSession?
    private var loading: Task<URL, Error>?
    private var generation = 0

    public init(source: URL?, directory: URL = URL.applicationSupportDirectory.appending(path: "Karaoke")) {
        self.source = source
        self.directory = directory
    }

    public var isReady: Bool { session != nil }
    public var isPreparing: Bool { loading != nil }

    /// Share only the installation. Opening a graph is serialized with inference and release,
    /// including when a mic tap is cancelled during ONNX session creation.
    public func prepare(mode: KaraokeMode = .stems,
                        canOpenStems: @Sendable () async -> Bool = { true }) async throws {
        if session?.mode == mode { return }
        if session != nil || (mode == .vocals && loading != nil) { release() }
        let ticket = generation
        do {
            let url: URL
            switch mode {
            case .vocals:
                guard let bundled = AutomixModel.vocals.bundledURL else { throw Failure.unavailable }
                url = bundled
            case .stems:
                let work = loading ?? Task(priority: .utility) { [source, directory] in
                    try await Self.install(source: source, directory: directory)
                }
                loading = work
                url = try await work.value
                guard ticket == generation else { throw CancellationError() }
                try Task.checkCancellation()
                let allowed = await canOpenStems()
                guard ticket == generation else { throw CancellationError() }
                loading = nil
                guard allowed else { throw Failure.unavailable }
            }
            try Task.checkCancellation()
            if session == nil {
                let opened = try KaraokeSession(url: url, mode: mode)
                try Task.checkCancellation()
                session = opened
            }
        } catch {
            if ticket == generation { loading = nil }
            if !(error is CancellationError) {
                Self.logger.error("Karaoke setup failed: \(error.localizedDescription)")
            }
            throw error
        }
    }

    /// Normalized SCNet input. The output groups are drums, bass, other and vocals.
    public func infer(spectrum: [Float]) throws -> [Float] {
        guard let session, session.mode == .stems else { throw Failure.unavailable }
        guard spectrum.count == Self.inputCount else { throw Failure.invalidSpectrum }
        var input = spectrum
        return try session.run(&input, pass: KaraokePass()) { _, output in
            Array(UnsafeBufferPointer(start: output, count: 4 * Self.inputCount))
        }
    }

    /// Disabling Karaoke drops the graph and stops any pending download, keeping verified weights.
    public func release() {
        generation += 1
        loading?.cancel()
        loading = nil
        session = nil
    }

    /// Only discard the downloaded weights after a failed device benchmark.
    public func discardWeights() {
        release()
        let file = directory.appending(path: Self.filename)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            try FileManager.default.removeItem(at: file)
        } catch {
            Self.logger.error("Could not remove Karaoke weights: \(error.localizedDescription)")
        }
    }

    private static func install(source: URL?, directory: URL) async throws -> URL {
        let destination = directory.appending(path: filename)
        if verified(destination) { return destination }
        guard let source, source.scheme == "https", source.host != nil else { throw Failure.missingSource }
        do {
            let (temporary, response) = try await URLSession.shared.download(from: source)
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.scheme == "https" else { throw Failure.invalidResponse }
            try Task.checkCancellation()
            guard verified(temporary) else { throw Failure.corruptWeights }
            var folder = directory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
            try Task.checkCancellation()
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
            } else {
                try FileManager.default.moveItem(at: temporary, to: destination)
            }
            return destination
        } catch {
            if !Task.isCancelled { logger.error("SCNet installation failed: \(error.localizedDescription)") }
            throw error
        }
    }

    private static func verified(_ file: URL) -> Bool {
        guard (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == byteCount,
              let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == digest
    }
}

extension KaraokeModel {
    public static let segmentSeconds = 343_980.0 / 44_100

    /// Decode only the playing rendition. All resampling, inference and packing happen
    /// off the audio tap. Pack directly from ORT's borrowed output to avoid a 44 MB copy.
    public func separate(file: URL, from start: Double) async throws -> KaraokeWindow {
        try await separate(file: file, from: start, pass: KaraokePass())
    }

    public func separate(file: URL, from start: Double, pass: KaraokePass) async throws -> KaraokeWindow {
        guard file.isFileURL else { throw Failure.missingSource }
        do {
            try Task.checkCancellation()
            guard let pcm = await AutomixAudioDecoder.decodeStereo(file, from: start, to: start + Self.segmentSeconds),
                  pcm.startSeconds.isFinite else { throw Failure.missingSource }
            try Task.checkCancellation()
            if pass.isCancelled { throw CancellationError() }
            guard let left = AutomixResampler.resample(pcm.left, from: pcm.sampleRate, to: 44_100),
                  let right = AutomixResampler.resample(pcm.right, from: pcm.sampleRate, to: 44_100),
                  let session else { throw Failure.unavailable }
            let count = min(343_980, left.count, right.count)
            guard count > 0 else { throw Failure.missingSource }
            let frames = (count + 1023) / 1024
            let content: KaraokeWindow.Content
            let valid: Bool
            switch session.mode {
            case .stems:
                var stems = [UInt16](repeating: 0, count: count * 8)
                var input = [Float](repeating: 0, count: Self.inputCount)
                var mean: Float = 0, sigma: Float = 0
                guard bc_stem_input(left, right, Int32(count), &input, &mean, &sigma) else {
                    throw Failure.invalidSpectrum
                }
                valid = try session.run(&input, pass: pass) { _, output in
                    bc_stem_synthesize(output, mean, sigma, Int32(count), &stems)
                }
                content = .stems(stems)
            case .vocals:
                var bytes = [UInt8](repeating: 0, count: frames * 2 * Self.bins * 4)
                let width = VocalTracker.fixedFrames
                guard let spec = VocalSpectrogram.compute(left: left, right: right),
                      spec.bins == Self.bins, spec.frames >= frames, spec.frames <= width else {
                    throw Failure.invalidSpectrum
                }
                var input = [Float](repeating: 0, count: 2 * Self.bins * width)
                input.withUnsafeMutableBufferPointer {
                    VocalTracker.fillFixedFrames($0, values: spec.values, bins: spec.bins, frames: spec.frames)
                }
                valid = try session.run(&input, pass: pass) { mix, output in
                    bc_vocal_shares(mix, output, Int32(width), Int32(frames), &bytes)
                }
                content = .vocals(bytes)
            }
            try Task.checkCancellation()
            if pass.isCancelled { throw CancellationError() }
            guard valid else { throw Failure.inference }
            return KaraokeWindow(start: pcm.startSeconds, content: content)
        } catch {
            if !Task.isCancelled && !pass.isCancelled { Self.logger.error("Stem analysis failed: \(error.localizedDescription)") }
            throw error
        }
    }
}
