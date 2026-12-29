import CoreImage
import CoreMedia
import CoreVideo
import Foundation

/// One serial model stream per open file. A discontinuity starts a new temporal window.
actor MediaPipeline {
    nonisolated let timeline: Timeline
    nonisolated let source: URL
    private let video: VideoInput?
    private let photo: StillInput?
    private let setup: DepthSetup
    private let context: CIContext
    private let input: CVPixelBuffer
    private let slot: ResultSlot
    private let focal: Double
    private var decoder: VideoDecoder?
    private var next = -1
    private var scaleRange: ClosedRange<Double>?

    static func open(_ url: URL, model: Variant, size: Resolution) async throws -> MediaPipeline {
        let photo: StillInput?
        let video: VideoInput?
        switch try FileKind.identify(url) {
        case .image:
            photo = try StillInput(url)
            video = nil
        case .video:
            photo = nil
            video = try await VideoInput.open(url)
        }
        try Task.checkCancellation()
        return try MediaPipeline(url, photo: photo, video: video, model: model, size: size)
    }

    private init(_ url: URL, photo: StillInput?, video: VideoInput?, model: Variant, size: Resolution) throws {
        self.source = url
        self.photo = photo
        self.video = video
        timeline = video?.timeline ?? .still
        let gpu = try GPU()
        let context = CIContext(mtlDevice: gpu.device, options: [.cacheIntermediates: false])
        self.context = context
        let (pack, setup, actual) = try Engine.prepare(model, preferred: size.function, gpu: gpu)
        defer { pack.discard() }
        self.setup = setup
        input = try Self.buffer(actual.width, actual.height)
        slot = try ResultSlot(gpu: gpu, spec: setup.spec)
        try Task.checkCancellation()
        if let photo, let mm = photo.focal35 {
            focal = mm * hypot(Double(photo.image.width), Double(photo.image.height)) / hypot(36, 24)
        } else {
            guard let estimator = try FieldOfView.beside(Variant.s.location, gpu: gpu) else {
                throw DemoError(tr("Could not estimate focal length."))
            }
            let samples = try video.map { try VideoDecoder($0, from: 0) }
            var values = [Double]()
            for i in 0..<min(FieldOfView.sampleCount, timeline.count) {
                try Task.checkCancellation()
                let px = try autoreleasepool {
                    let image = try Self.read(photo: photo, decoder: samples, index: i)
                    let w = Int(image.extent.width.rounded())
                    let h = Int(image.extent.height.rounded())
                    let factor = min(1, 1920.0 / Double(max(w, h)))
                    let width = max(16, Int(Double(w) * factor))
                    let height = max(16, Int(Double(h) * factor))
                    let buf = try Self.buffer(width, height)
                    let fitted = Self.fit(image, width: width, height: height)
                    context.render(
                        fitted, to: buf, bounds: CGRect(x: 0, y: 0, width: width, height: height),
                        colorSpace: DepthFrame.rgb)
                    return try estimator.fileFocalPixels(buf) * Double(w) / Double(width)
                }
                values.append(px)
            }
            focal = values.sorted()[(values.count - 1) / 2]
        }
    }

    private static func buffer(_ w: Int, _ h: Int) throws -> CVPixelBuffer {
        let attrs: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [String: Any](), kCVPixelBufferMetalCompatibilityKey: true,
        ]
        var result: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &result)
        guard let result else { throw DemoError(tr("Could not create an image.")) }
        return result
    }

    private static func read(photo: StillInput?, decoder: VideoDecoder?, index: Int) throws -> CIImage {
        if let photo { return CIImage(cgImage: photo.image) }
        guard let decoder else { throw DemoError(tr("Unable to read this video.")) }
        return try decoder.read(index)
    }

    private static func fit(_ source: CIImage, width: Int, height: Int) -> CIImage {
        let extent = source.extent
        return source.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(
                by: CGAffineTransform(scaleX: CGFloat(width) / extent.width, y: CGFloat(height) / extent.height)
            )
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    }

    func frame(_ index: Int) throws -> DepthFrame {
        guard timeline.times.indices.contains(index) else {
            throw DemoError(tr("Could not decode frame %d.", index + 1))
        }
        try Task.checkCancellation()
        if index != next {
            let start = max(0, index - max(0, setup.spec.window - 1))
            decoder = try video.map { try VideoDecoder($0, from: start) }
            setup.runner.stream.reset()
            next = start
        }
        do {
            while next <= index {
                try Task.checkCancellation()
                let result = try autoreleasepool { try process(next, display: next == index) }
                next += 1
                if let result { return result }
            }
            throw DemoError(tr("Could not decode frame %d.", index + 1))
        } catch {
            next = -1
            decoder = nil
            throw error
        }
    }

    private func process(_ index: Int, display: Bool) throws -> DepthFrame? {
        let image: CIImage
        do {
            image = try Self.read(photo: photo, decoder: decoder, index: index)
        } catch {
            try Task.checkCancellation()
            guard let video, index > 8 else { throw error }
            // A clipped track can start after the requested sample. Re-read from its origin.
            decoder = try VideoDecoder(video, from: 0)
            image = try Self.read(photo: nil, decoder: decoder, index: index)
        }
        let mw = setup.spec.width
        let mh = setup.spec.height
        let scale = min(CGFloat(mw) / image.extent.width, CGFloat(mh) / image.extent.height)
        let w = max(2, min(mw, Int((image.extent.width * scale / 2).rounded()) * 2))
        let h = max(2, min(mh, Int((image.extent.height * scale / 2).rounded()) * 2))
        let x = (mw - w) / 2
        let y = (mh - h) / 2
        let visible = Self.fit(image, width: w, height: h)
        // Replicate edges into the unused part of the fixed Core ML input. Never measure that padding.
        let padded = visible.clampedToExtent().transformed(
            by: CGAffineTransform(translationX: CGFloat(x), y: CGFloat(y)))
        context.render(
            padded, to: input, bounds: CGRect(x: 0, y: 0, width: mw, height: mh), colorSpace: DepthFrame.rgb)
        try setup.runner.process(input, into: slot)
        guard display else { return nil }
        try Task.checkCancellation()
        let depth = slot.inverseDepth
        CVPixelBufferLockBaseAddress(depth, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depth, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(depth),
            let original = context.createCGImage(
                visible, from: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA8, colorSpace: DepthFrame.rgb)
        else { throw DemoError(tr("Could not create an image.")) }
        let bytes = CVPixelBufferGetBytesPerRow(depth)
        let factor = Float(focal * Double(w) / Double(image.extent.width) / Double(mw))
        var values = [Float](repeating: 0, count: w * h)
        for row in 0..<h {
            let ptr = base.advanced(by: (row + y) * bytes).assumingMemoryBound(to: Float16.self)
            for col in 0..<w {
                let v = Float(ptr[col + x])
                if v.isFinite && v > 0 { values[row * w + col] = factor / v }
            }
        }
        if scaleRange == nil {
            var valid = [Float]()
            for j in stride(from: 0, to: h, by: 4) {
                for i in stride(from: 0, to: w, by: 4) {
                    let z = values[j * w + i]
                    if z.isFinite && z > 0 { valid.append(z) }
                }
            }
            guard !valid.isEmpty else { throw DemoError(tr("No depth found in this frame.")) }
            valid.sort()
            let near = Double(valid[valid.count / 20])
            let far = Double(valid[valid.count * 19 / 20])
            scaleRange = near...max(near * 1.01, far)
        }
        return try DepthFrame(index: index, original: original, meters: values, range: scaleRange!)
    }

    func exportVideo(
        to destination: URL, mode: Composition, grayscale: Bool,
        progress: @Sendable (Double) -> Void
    ) throws {
        guard video != nil else { throw DemoError(tr("No readable video track.")) }
        next = -1
        defer {
            decoder = nil
            next = -1
        }
        try FileOutput.save(destination, source: source) { temp in
            let first = try frame(0)
            let writer = try MovieOutput(
                temp, width: first.width * (mode == .compare ? 2 : 1), height: first.height)
            defer { writer.cancelIfActive() }
            for index in timeline.times.indices {
                try Task.checkCancellation()
                try autoreleasepool {
                    let item = try index == 0 ? first : frame(index)
                    try writer.append(item, mode: mode, grayscale: grayscale, at: timeline.time(index))
                }
                progress(Double(index + 1) / Double(timeline.count))
            }
            try writer.finish(duration: CMTimeSubtract(timeline.end, timeline.times[0]))
        }
    }
}
