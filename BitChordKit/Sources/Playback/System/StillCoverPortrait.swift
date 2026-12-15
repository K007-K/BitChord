// Renders and caches silent, motionless 3:4 Lock Screen clips from the current album cover.
#if os(iOS)
import AVFoundation
import BitChordCore
import CoreImage
import CoreVideo
import CryptoKit
import Foundation

@available(iOS 26.0, *)
enum StillCoverPortrait {
    private static let width = 768
    private static let height = 1024
    private static let canvas = CGRect(x: 0, y: 0, width: width, height: height)
    // Software rendering also works while audio is playing behind a locked screen.
    private static let context = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
    private enum Failure: Error { case invalidImage, missingBuffer, unsupportedEncoder, incompleteVideo }

    static func make(from data: Data) async throws -> NowPlayingAnimatedArtwork {
        let files = FileManager.default
        let directory = URL.cachesDirectory.appending(path: "com.music.bitchord/lock-portraits", directoryHint: .isDirectory)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let identifier = "still-v2-" + digest
        let destination = directory.appending(path: identifier + ".mp4")
        let temporary = directory.appending(path: UUID().uuidString + ".partial.mp4")
        do {
            try Task.checkCancellation()
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            if files.fileExists(atPath: destination.path) {
                try files.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path)
            } else {
                defer {
                    if files.fileExists(atPath: temporary.path) { remove(temporary) }
                }
                let frame = try render(data)
                try Task.checkCancellation()
                try await encode(frame, to: temporary)
                try Task.checkCancellation()
                // Only expose completed files. Another player may have finished the same cover.
                if !files.fileExists(atPath: destination.path) {
                    try files.moveItem(at: temporary, to: destination)
                }
            }
            trim(directory, keeping: destination)
            return NowPlayingAnimatedArtwork(fileURL: destination, pixels: canvas.size, artworkID: identifier)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
    }

    private static func render(_ data: Data) throws -> CVReadOnlyPixelBuffer {
        guard let cover = CIImage(data: data, options: [.applyOrientationProperty: true]),
              cover.extent.width > 0, cover.extent.height > 0 else { throw Failure.invalidImage }
        let x = canvas.width / cover.extent.width
        let y = canvas.height / cover.extent.height
        func centered(_ scale: CGFloat) -> CIImage {
            let scaled = cover.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            return scaled.transformed(by: CGAffineTransform(translationX: canvas.midX - scaled.extent.midX,
                                                             y: canvas.midY - scaled.extent.midY))
        }
        let background = centered(max(x, y)).clampedToExtent()
            .applyingGaussianBlur(sigma: 36).cropped(to: canvas)
        let composite = centered(min(x, y)).composited(over: background)
            .composited(over: CIImage(color: .black).cropped(to: canvas))
        var storage: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes, &storage) == kCVReturnSuccess,
              let buffer = storage else { throw Failure.missingBuffer }
        context.render(composite, to: buffer, bounds: canvas, colorSpace: CGColorSpace(name: CGColorSpace.itur_709))
        return CVReadOnlyPixelBuffer(unsafeBuffer: buffer)
    }

    private static func encode(_ frame: CVReadOnlyPixelBuffer, to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoExpectedSourceFrameRateKey: 4,
                AVVideoAllowFrameReorderingKey: false,
                AVVideoAverageBitRateKey: 500_000
            ]
        ])
        guard writer.canAdd(input) else { throw Failure.unsupportedEncoder }
        let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
        do {
            try writer.start()
            writer.startSession(atSourceTime: .zero)
            // Sixteen timestamps share one immutable frame. No audio track or motion.
            for index in 0..<16 {
                try Task.checkCancellation()
                try await receiver.append(frame, with: CMTime(value: Int64(index), timescale: 4))
            }
            writer.endSession(atSourceTime: CMTime(seconds: 4, preferredTimescale: 4))
            receiver.finish()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? Failure.incompleteVideo }
        } catch {
            if writer.status == .writing { writer.cancelWriting() }
            throw error
        }
    }

    private static func remove(_ url: URL) {
        do { try FileManager.default.removeItem(at: url) }
        catch { DebugLog.d("LockArtwork", "Could not remove an old portrait") }
    }

    private static func trim(_ directory: URL, keeping current: URL) {
        do {
            let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
            let contents = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
            let now = Date()
            var bytes = 0
            let entries = try contents.map { file in
                let values = try file.resourceValues(forKeys: keys)
                return (file: file, modified: values.contentModificationDate ?? .distantPast, bytes: values.fileSize ?? 0)
            }
            for entry in entries.sorted(by: { $0.modified > $1.modified }) {
                let file = entry.file
                let age = now.timeIntervalSince(entry.modified)
                if file.lastPathComponent.hasSuffix(".partial.mp4") {
                    if age > 3600 { remove(file) }
                    continue
                }
                bytes += entry.bytes
                if file != current && (age > 7 * 86400 || bytes > 12 * 1024 * 1024) { remove(file) }
            }
        } catch {
            DebugLog.d("LockArtwork", "Portrait cache cleanup deferred")
        }
    }
}
#endif
