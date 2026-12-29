import CoreGraphics
import Foundation
import ImageIO

@main struct MediaCheck {
    static func main() async {
        do {
            try await check()
            print("PASS · media round trip")
        } catch {
            print("FAIL · \(error)")
            exit(1)
        }
    }
    static func check() async throws {
        let fm = FileManager.default
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let dir = URL(fileURLWithPath: CommandLine.arguments[2])
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let kind = try FileKind.identify(source)
        let pipe = try await MediaPipeline.open(source, model: .s, size: Resolution.presets[0])
        let t = pipe.timeline
        let first = try await pipe.frame(0)
        print(
            "Opened \(first.width)x\(first.height) frames=\(t.count) duration=\(t.duration) depth=\(first.range)")
        precondition(first.range.lowerBound > 0 && first.range.upperBound.isFinite)
        try first.writePNG(dir.appendingPathComponent("depth.png"), mode: .depth, grayscale: false, metric: false)
        try first.writePNG(
            dir.appendingPathComponent("compare.png"), mode: .compare, grayscale: false, metric: false)
        try first.writePNG(
            dir.appendingPathComponent("overlay.png"), mode: .overlay, grayscale: true, metric: false)
        let metric = dir.appendingPathComponent("metric.png")
        try first.writePNG(metric, mode: .depth, grayscale: false, metric: true)
        let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(metric as CFURL, nil)!, 0, nil)!
        precondition(image.bitsPerComponent == 16)
        print("center", first.sample(CGPoint(x: 0.5, y: 0.5)) ?? -1)
        do {
            try FileOutput.save(source, source: source) { _ in fatalError("source must be protected") }
            fatalError("source must be protected")
        } catch is DemoError {}
        if kind == .video {
            let targets =
                t.count <= 90
                ? Array((0..<t.count).reversed()) : [t.count - 1, t.count / 2, max(0, t.count / 2 - 1), 0]
            for i in targets {
                let current = try await pipe.frame(i)
                precondition(current.index == i)
            }
            print("PASS · random access to \(targets.count) frames")
            let output = dir.appendingPathComponent("result.mp4")
            try await pipe.exportVideo(to: output, mode: .compare, grayscale: false) { _ in }
            let written = try await VideoInput.open(output)
            print("Video output frames=\(written.timeline.count) duration=\(written.timeline.duration)")
            precondition(written.timeline.count == t.count && abs(written.timeline.duration - t.duration) < 0.003)
            for i in 0..<t.count {
                precondition(abs(written.timeline.time(i).seconds - t.time(i).seconds) < 0.002)
            }
            let old = try Data(contentsOf: output)
            let task = Task {
                try await pipe.exportVideo(to: output, mode: .depth, grayscale: true) { p in
                    if p > 0.15 { withUnsafeCurrentTask { $0?.cancel() } }
                }
            }
            do {
                try await task.value
                fatalError("expected cancellation")
            } catch is CancellationError {}
            let after = try Data(contentsOf: output)
            precondition(after == old)
            let files = try fm.contentsOfDirectory(atPath: dir.path)
            precondition(!files.contains(where: { $0.hasPrefix(".depthstudio-") }))
            print("PASS · seek, timestamps, safe cancellation")
        }
    }
}
