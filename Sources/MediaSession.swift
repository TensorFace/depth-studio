import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ExportKind {
    case png, metric, movie
}

@MainActor final class MediaSession: ObservableObject {
    @Published private(set) var url: URL?
    @Published private(set) var video = false
    @Published private(set) var timeline = Timeline.still
    @Published private(set) var frame: DepthFrame?
    @Published private(set) var playing = false
    @Published private(set) var seeking = false
    @Published private(set) var progress: Double?
    @Published private(set) var saved: URL?
    @Published var error: String?
    @Published var mode = Composition.compare
    @Published var gray = false
    @Published var split: CGFloat = 0.5
    @Published var pin: CGPoint?
    @Published var cursor: CGPoint?
    @Published var targeted = false
    private var pipeline: MediaPipeline?
    private var work: Task<Void, Never>?
    private var exporting: Task<Void, Never>?
    private var request = 0
    private var requestedIndex = 0

    var active: Bool { url != nil }
    var index: Int { frame?.index ?? 0 }
    var canSave: Bool { frame != nil && progress == nil && !seeking }

    func choose(_ camera: Session, kind: FileKind? = nil) {
        guard camera.idle, !camera.manager, progress == nil else { return }
        pause()
        let open = NSOpenPanel()
        open.canChooseDirectories = false
        open.allowsMultipleSelection = false
        switch kind {
        case .image: open.allowedContentTypes = [.image]
        case .video: open.allowedContentTypes = [.movie]
        case nil: open.allowedContentTypes = [.image, .movie]
        }
        open.begin { [weak self] response in
            guard response == .OK, let url = open.url else { return }
            self?.open(url, camera)
        }
    }

    func open(_ file: URL, _ camera: Session) {
        guard camera.idle, !camera.manager, progress == nil else {
            error = tr("Stop the current session before opening a file.")
            return
        }
        guard camera.ready else {
            error = tr("Download the base models before opening a file.")
            return
        }
        let kind: FileKind
        do { kind = try FileKind.identify(file) } catch {
            self.error = error.localizedDescription
            return
        }
        close()
        url = file
        video = kind == .video
        let model = camera.model
        let size = camera.size
        let run = request
        work = Task {
            do {
                let pipe = try await MediaPipeline.open(file, model: model, size: size)
                try Task.checkCancellation()
                let start = try await pipe.frame(0)
                guard request == run else { return }
                pipeline = pipe
                timeline = pipe.timeline
                frame = start
                work = nil
            } catch {
                guard request == run else { return }
                close()
                self.error = error.localizedDescription
            }
        }
    }

    func pause() {
        guard frame != nil else { return }
        request += 1
        work?.cancel()
        work = nil
        playing = false
        seeking = false
        requestedIndex = index
    }
    func close() {
        guard progress == nil else { return }
        request += 1
        work?.cancel()
        work = nil
        pipeline = nil
        frame = nil
        timeline = .still
        requestedIndex = 0
        url = nil
        saved = nil
        pin = nil
        cursor = nil
        error = nil
        video = false
        playing = false
        seeking = false
    }

    func step(_ offset: Int) { seek(to: requestedIndex + offset) }
    func seek(to desired: Int, play: Bool = false) {
        guard let pipeline, video, progress == nil else { return }
        pause()
        let target = max(0, min(timeline.count - 1, desired))
        requestedIndex = target
        let run = request
        playing = play
        seeking = !play
        work = Task {
            do {
                var position = target
                var deadline = ContinuousClock.now
                repeat {
                    let current = try await pipeline.frame(position)
                    try Task.checkCancellation()
                    if play { try await Task.sleep(until: deadline, clock: .continuous) }
                    guard request == run else { return }
                    frame = current
                    requestedIndex = position
                    position += 1
                    if !play || position >= timeline.count { break }
                    let period = timeline.time(position).seconds - timeline.time(position - 1).seconds
                    deadline = max(deadline.advanced(by: .seconds(period)), .now)
                } while !Task.isCancelled
            } catch {
                if run == request && !Task.isCancelled { self.error = error.localizedDescription }
            }
            if request == run {
                playing = false
                seeking = false
                requestedIndex = index
                work = nil
            }
        }
    }
    func togglePlayback() {
        guard video, frame != nil, progress == nil else { return }
        if playing { pause() } else { seek(to: index + 1 < timeline.count ? index + 1 : 0, play: true) }
    }

    func save(_ kind: ExportKind, view: Composition) {
        guard canSave, let pipeline, let frame, let url else { return }
        pause()
        let movie = kind == .movie
        let panel = NSSavePanel()
        panel.allowedContentTypes = movie ? [.mpeg4Movie] : [.png]
        panel.canCreateDirectories = true
        let suffix =
            kind == .metric ? "depth-mm" : (view == .compare ? "compare" : view == .overlay ? "overlay" : "depth")
        let number = video && !movie ? "-\(frame.index+1)" : ""
        panel.nameFieldStringValue =
            url.deletingPathExtension().lastPathComponent + "-" + suffix + number + (movie ? ".mp4" : ".png")
        let grayscale = gray
        panel.message =
            movie
            ? tr("H.264 video without audio. The original frame timing is preserved.")
            : kind == .metric
                ? tr("16-bit depth in millimeters. 0 is invalid, 65535 is the maximum.")
                : tr("PNG without labels or measurement pins.")
        panel.begin { [weak self] response in
            guard let self, response == .OK, let destination = panel.url, self.pipeline === pipeline else {
                return
            }
            self.progress = 0
            self.saved = nil
            self.exporting = Task {
                defer {
                    self.progress = nil
                    self.exporting = nil
                }
                do {
                    if movie {
                        try await pipeline.exportVideo(to: destination, mode: view, grayscale: grayscale) {
                            [weak self] fraction in
                            Task { @MainActor in
                                if let self, let previous = self.progress, fraction > previous {
                                    self.progress = fraction
                                }
                            }
                        }
                    } else {
                        try await pipeline.exportStill(
                            frame, to: destination, mode: view, grayscale: grayscale, metric: kind == .metric)
                    }
                    self.saved = destination
                } catch is CancellationError {} catch { self.error = error.localizedDescription }
            }
        }
    }
    func cancelExport() { exporting?.cancel() }
    func cancelAndWait() async {
        exporting?.cancel()
        await exporting?.value
    }
    func dismissSaved() { saved = nil }
}

extension MediaPipeline {
    func exportStill(_ frame: DepthFrame, to url: URL, mode: Composition, grayscale: Bool, metric: Bool) throws {
        try FileOutput.save(url, source: source) { temp in
            try frame.writePNG(temp, mode: mode, grayscale: grayscale, metric: metric)
        }
    }
}
