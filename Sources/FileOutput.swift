@preconcurrency import AVFoundation
import Foundation

enum FileOutput {
    static func save(_ url: URL, source: URL, write: (URL) throws -> Void) throws {
        let fm = FileManager.default
        let target = url.resolvingSymlinksInPath().standardizedFileURL
        let input = source.resolvingSymlinksInPath().standardizedFileURL
        let lhs = try? input.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        let rhs = try? target.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        guard input != target, lhs?.isEqual(rhs) != true else {
            throw DemoError(tr("Choose a different name to protect the source file."))
        }
        try Task.checkCancellation()
        let temp = url.deletingLastPathComponent().appendingPathComponent(".depthstudio-" + UUID().uuidString)
            .appendingPathExtension(url.pathExtension)
        defer { try? fm.removeItem(at: temp) }
        try write(temp)
        try Task.checkCancellation()
        if fm.fileExists(atPath: url.path) {
            _ = try fm.replaceItemAt(url, withItemAt: temp)
        } else {
            try fm.moveItem(at: temp, to: url)
        }
    }
}

final class MovieOutput {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adapter: AVAssetWriterInputPixelBufferAdaptor
    private let width: Int, height: Int

    init(_ url: URL, width: Int, height: Int) throws {
        self.width = width
        self.height = height
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: max(2_000_000, width * height * 8),
                    AVVideoAllowFrameReorderingKey: false,
                ],
            ])
        input.expectsMediaDataInRealTime = false
        adapter = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            ])
        guard writer.canAdd(input) else { throw DemoError(tr("Cannot encode this video size.")) }
        writer.add(input)
        writer.movieTimeScale = 60000
        input.mediaTimeScale = 60000
        guard writer.startWriting() else { throw writer.error ?? DemoError(tr("Cannot encode this video size.")) }
        writer.startSession(atSourceTime: .zero)
    }

    func append(_ frame: DepthFrame, mode: Composition, grayscale: Bool, at time: CMTime) throws {
        let deadline = Date().addingTimeInterval(60)
        while !input.isReadyForMoreMediaData {
            try Task.checkCancellation()
            guard writer.status == .writing, Date() < deadline else {
                throw writer.error ?? DemoError(tr("Video encoder stalled."))
            }
            Thread.sleep(forTimeInterval: 0.005)
        }
        var buffer: CVPixelBuffer?
        guard let pool = adapter.pixelBufferPool,
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer
        else { throw DemoError(tr("Could not create an image.")) }
        do {
            CVPixelBufferLockBaseAddress(buffer, [])
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            guard let base = CVPixelBufferGetBaseAddress(buffer),
                let ctx = CGContext(
                    data: base, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: DepthFrame.rgb,
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
            else { throw DemoError(tr("Could not create an image.")) }
            frame.draw(in: ctx, mode: mode, grayscale: grayscale)
        }
        guard adapter.append(buffer, withPresentationTime: time) else {
            throw writer.error ?? DemoError(tr("Could not write the video."))
        }
    }

    func finish(duration: CMTime) throws {
        input.markAsFinished()
        writer.endSession(atSourceTime: duration)
        let signal = DispatchSemaphore(value: 0)
        writer.finishWriting { signal.signal() }
        guard signal.wait(timeout: .now() + 90) == .success, writer.status == .completed else {
            throw writer.error ?? DemoError(tr("Could not write the video."))
        }
    }
    func cancelIfActive() { if writer.status == .writing { writer.cancelWriting() } }
}
