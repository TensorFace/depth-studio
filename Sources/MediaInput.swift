@preconcurrency import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

enum FileKind {
    case image, video

    static func identify(_ url: URL) throws -> Self {
        guard url.isFileURL, let type = UTType(filenameExtension: url.pathExtension) else {
            throw DemoError(tr("Choose a local image or video file."))
        }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) { return .video }
        throw DemoError(tr("Choose a local image or video file."))
    }
}

struct Timeline: Sendable {
    let times: [CMTime]
    let end: CMTime
    var count: Int { times.count }
    var duration: Double { CMTimeSubtract(end, times[0]).seconds }
    func time(_ index: Int) -> CMTime { CMTimeSubtract(times[index], times[0]) }
    static let still = Timeline(times: [.zero], end: .zero)
}

struct VideoInput: Sendable {
    let asset: AVURLAsset
    let track: AVAssetTrack
    let transform: CGAffineTransform
    let timeline: Timeline

    static func open(_ url: URL) async throws -> VideoInput {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw DemoError(tr("No readable video track."))
        }
        let span = try await track.load(.timeRange)
        let transform = try await track.load(.preferredTransform)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? DemoError(tr("Unable to read this video.")) }
        defer { reader.cancelReading() }
        // Presentation times retain variable frame rates and put B-frames in display order.
        var points: [CMTime] = []
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let pts = sample.outputPresentationTimeStamp
            guard sample.numSamples > 0, (sample.sampleAttachments.first?[.doNotDisplay] as? Bool) != true,
                pts.isNumeric, pts >= span.start, pts < span.end
            else { continue }
            points.append(pts)
        }
        if let error = reader.error { throw error }
        points.sort()
        var times: [CMTime] = []
        for pts in points where times.last != pts { times.append(pts) }
        guard !times.isEmpty else { throw DemoError(tr("No readable video track.")) }
        return VideoInput(
            asset: asset, track: track, transform: transform, timeline: Timeline(times: times, end: span.end))
    }
}

final class VideoDecoder {
    let video: VideoInput
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput

    init(_ video: VideoInput, from index: Int) throws {
        self.video = video
        reader = try AVAssetReader(asset: video.asset)
        output = AVAssetReaderTrackOutput(
            track: video.track,
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw DemoError(tr("Unable to read this video.")) }
        reader.add(output)
        // At an edit or GOP boundary AVFoundation may skip the initial B-frames.
        // Start a little earlier, then discard decoded frames by presentation time.
        let lead = max(0, index - 8)
        reader.timeRange = CMTimeRange(start: video.timeline.times[lead], end: video.timeline.end)
        guard reader.startReading() else { throw reader.error ?? DemoError(tr("Unable to read this video.")) }
    }
    deinit { reader.cancelReading() }

    func read(_ index: Int) throws -> CIImage {
        let wanted = video.timeline.times[index]
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let pts = sample.outputPresentationTimeStamp
            if pts < wanted { continue }
            guard pts == wanted, let buffer = sample.imageBuffer else { break }
            // AVFoundation uses top-left coordinates. Core Image uses a bottom-left origin.
            let flip = CGAffineTransform(scaleX: 1, y: -1)
            let matrix = flip.concatenating(video.transform).concatenating(flip)
            return CIImage(cvPixelBuffer: buffer).transformed(by: matrix)
        }
        throw reader.error ?? DemoError(tr("Could not decode frame %d.", index + 1))
    }
}

struct StillInput: Sendable {
    let image: CGImage
    let focal35: Double?
    init(_ url: URL) throws {
        let options =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 4096,
            ] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        else {
            throw DemoError(tr("Unable to read this image."))
        }
        image = decoded
        let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let exif = info?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let mm = (exif?[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber)?.doubleValue ?? 0
        focal35 = mm > 0 ? mm : nil
    }
}
