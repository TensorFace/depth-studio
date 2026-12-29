@preconcurrency import AVFoundation
import MetalKit
import SwiftUI

struct DemoError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
func note(_ message: String) { FileHandle.standardError.write(Data((message + "\n").utf8)) }

struct Engine: Sendable {
    let gpu: GPU
    var compiled: CompiledPackage
    var variant: Variant
    let fov: FieldOfView?
    let worker: Worker
    let mailbox: Mailbox
    let metrics: Metrics
    var sizes: [Resolution]
    var initial: Resolution

    static func prepare(_ model: Variant, preferred: String, gpu: GPU, existing: CompiledPackage? = nil) throws
        -> (CompiledPackage, DepthSetup, Resolution)
    {
        let pack = try existing ?? CompiledPackage(model.location, computeUnits: .gpu)
        do {
            let list = Resolution.list(functions: pack.functionNames)
            guard let res = list.first(where: { $0.function == preferred }) ?? list.first else {
                throw DemoError(tr("No supported resolution available."))
            }
            let setup = try DepthSetup.make(compiled: pack, function: res.function, gpu: gpu)
            guard setup.spec.preset == "depthpro2-" + model.rawValue else {
                throw DemoError(tr("Unexpected model metadata."))
            }
            return (pack, setup, res)
        } catch {
            if existing == nil { pack.discard() }
            throw error
        }
    }
    init(preferred: String, variant: Variant) throws {
        let g = try GPU()
        let (pack, setup, size) = try Self.prepare(variant, preferred: preferred, gpu: g)
        self.variant = variant
        let box = Mailbox()
        let counters = Metrics()
        gpu = g
        compiled = pack
        do { fov = try FieldOfView.beside(Variant.s.location, gpu: g) } catch {
            pack.discard()
            throw error
        }
        sizes = setup.resolutions
        initial = size
        mailbox = box
        metrics = counters
        worker = Worker(runner: setup.runner, mailbox: box, metrics: counters, minDepth: nil, maxDepth: nil)
    }
}

@MainActor
final class Session: ObservableObject {
    @Published var retryable = false
    @Published var estimating = false
    @Published var status = tr("Loading depth model…")
    @Published var problem: String?
    @Published var blocked = false
    @Published var running = false
    @Published var paused = false
    @Published var busy = false
    @Published private(set) var active = false
    @Published private(set) var stopping = false
    private var operation: Task<Void, Never>?
    private var token = 0
    private var requesting = false
    var idle: Bool { !active && !stopping }
    var sizes: [Resolution] { engine?.sizes ?? Resolution.presets }
    var ready: Bool { installed.contains(.s) }
    var canStart: Bool {
        ready && idle && !busy && installed.contains(model)
            && (selected != nil || AVCaptureDevice.authorizationStatus(for: .video) != .authorized)
    }
    var phase: String {
        if stopping { return tr("Stopping") }
        if idle { return tr("Standby") }
        if paused { return tr("Paused") }
        if problem != nil { return tr("Disconnected") }
        return running ? tr("Live") : tr("Preparing")
    }
    @Published var range: ClosedRange<Double>?
    @Published var focal = "—"
    @Published var stats = Metrics.Snapshot()
    @Published var cameras = [AVCaptureDevice]()
    @Published var selected: AVCaptureDevice?
    @Published var size = Resolution(function: "res_640x360", width: 640, height: 360)
    @Published var notice: String?
    @Published var pin: CGPoint?
    @Published var pointer: CGPoint?
    @Published var value: Double?
    @Published var mode = UserDefaults.standard.integer(forKey: "mode") {
        didSet {
            UserDefaults.standard.set(mode, forKey: "mode")
            updateDisplay()
            pointer = nil
            pin = nil
            value = nil
        }
    }
    @Published var gray = UserDefaults.standard.bool(forKey: "gray") {
        didSet {
            UserDefaults.standard.set(gray, forKey: "gray")
            updateDisplay()
        }
    }
    @Published var mirror = UserDefaults.standard.object(forKey: "mirror") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(mirror, forKey: "mirror")
            pin = nil
            readPoint()
            updateDisplay()
        }
    }
    @Published var model: Variant = .s
    @Published var installed = Set(Variant.allCases.filter { $0.available })
    @Published var downloading: Variant?
    @Published var progress = 0.0
    @Published var modelError: String?
    @Published var manager = false
    @Published var memory = 0.0
    private var transfer: Task<Void, Never>?
    @Published var split = UserDefaults.standard.object(forKey: "split") as? Double ?? 0.5 {
        didSet { updateDisplay() }
    }
    @Published var fill = UserDefaults.standard.bool(forKey: "fill") {
        didSet {
            UserDefaults.standard.set(fill, forKey: "fill")
            resetZoom()
        }
    }
    @Published var zoom: Double = 1 {
        didSet {
            if zoom == 1 { pan = .zero }
            updateDisplay()
        }
    }
    @Published var pan = CGPoint.zero { didSet { updateDisplay() } }
    @Published var hoverRight = false
    func layout(_ canvas: CGSize) -> Viewport {
        Viewport(
            canvas: canvas, ratio: CGFloat(size.width) / CGFloat(size.height), split: mode == 0 ? split : 1,
            fill: fill, zoom: zoom, offset: pan)
    }
    func resetZoom() {
        pan = .zero
        zoom = 1
        updateDisplay()
    }
    func finishSplit(_ value: Double) {
        split = max(0.15, min(0.85, value))
        UserDefaults.standard.set(split, forKey: "split")
    }
    func download(_ v: Variant) {
        guard v == .s || ready, downloading == nil, !installed.contains(v) else { return }
        modelError = nil
        downloading = v
        progress = 0
        transfer = Task { [self] in
            defer {
                downloading = nil
                transfer = nil
            }
            do {
                try await v.fetch { [weak self] amount in
                    Task { @MainActor in
                        guard let self, self.downloading == v, amount > self.progress + 0.002 || amount == 1 else {
                            return
                        }
                        self.progress = amount
                    }
                }
                installed.insert(v)
                tell(tr("Downloaded model %@", v.title))
            } catch {
                if !Task.isCancelled {
                    modelError = tr("Failed to download %@. ", v.title) + error.localizedDescription
                }
            }
        }
    }
    func cancelDownload() { transfer?.cancel() }
    func remove(_ v: Variant) {
        guard v != .s, v != model, !busy, downloading != v else { return }
        do {
            try v.uninstall()
            installed.remove(v)
            modelError = nil
        } catch { modelError = error.localizedDescription }
    }
    private(set) var surface = MTKView(frame: .zero)
    private var renderer: Renderer?
    private var camera: Camera?
    private var generation = 0
    private var started = false
    private var ticker: Timer?
    private var count = 0
    private var toast: Task<Void, Never>?
    private var observer: NSKeyValueObservation?
    private var discovery = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video,
        position: .unspecified)
    private(set) var engine: Engine?

    func prepare() {
        guard !started else { return }
        started = true
        CompiledPackage.removeOnInterrupt()
        CompiledPackage.removeStale()
        let defaults = UserDefaults.standard
        let wanted = Variant(rawValue: defaults.string(forKey: "variant") ?? "s") ?? .s
        model = installed.contains(wanted) ? wanted : .s
        if let previous = sizes.first(where: { $0.function == defaults.string(forKey: "resolution") }) {
            size = previous
        }
        observer = discovery.observe(\.devices) { [weak self] _, _ in
            Task { @MainActor in self?.list() }
        }
        list()
        note("standby · \(model.title) \(size.title) · devices \(cameras.count) · engine nil")
    }

    func start() {
        guard ready, idle, !manager, !busy else { return }
        token += 1
        let run = token
        active = true
        busy = true
        problem = nil
        blocked = false
        retryable = false
        estimating = false
        status = tr("Preparing camera…")
        operation = Task { await load(run) }
    }

    private func load(_ run: Int) async {
        guard active, run == token else { return }
        do {
            requesting = true
            status = tr("Waiting for camera permission…")
            note("requesting camera")
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard active, run == token else { return }
            requesting = false
            guard granted else {
                blocked = true
                stop(message: tr("Allow camera access for Depth Studio in System Settings."))
                return
            }
            scan()
            guard selected != nil else {
                stop(message: tr("Connect a compatible camera or choose another resolution."))
                return
            }
            let preferred = size.function
            let wanted = model
            status = tr("Loading %@ · %@…", wanted.title, size.title)
            note("loading \(wanted.title) \(size.title)")
            let e = try await Task.detached(priority: .userInitiated) {
                if wanted != .s, wanted.available,
                    let candidate = try? Engine(preferred: preferred, variant: wanted)
                {
                    return candidate
                }
                return try Engine(preferred: preferred, variant: .s)
            }.value
            guard active, run == token else {
                e.compiled.discard()
                return
            }
            engine = e
            model = e.variant
            if wanted != model {
                tell(tr("Selected model unavailable. Switched to S."))
                UserDefaults.standard.set("s", forKey: "variant")
            }
            surface.device = e.gpu.device
            surface.isPaused = true
            surface.enableSetNeedsDisplay = false
            surface.colorPixelFormat = .bgra8Unorm
            let renderer = try Renderer(gpu: e.gpu, view: surface, worker: e.worker, metrics: e.metrics)
            self.renderer = renderer
            surface.delegate = renderer
            size = e.initial
            updateDisplay()
            e.worker.start { [weak self] in
                DispatchQueue.main.async {
                    guard let self, self.active, self.token == run, !self.paused else { return }
                    self.surface.draw()
                }
            }
            ticker = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            busy = false
            list()
        } catch {
            guard run == token else { return }
            note("load error: \(error)")
            stop(message: error.localizedDescription)
        }
    }

    func permissionChanged() {
        guard idle else { return }
        if blocked && AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            blocked = false
            problem = nil
        }
        list()
    }

    func updateDisplay() {
        renderer?.viewport = layout(surface.bounds.size)
        renderer?.mode = SIMD4(Int32(mode), mirror ? 1 : 0, gray ? 1 : 0, 0)
        if running { surface.draw() }
    }
    private func cover(_ r: Resolution) -> CMVideoDimensions {
        let f = engine?.fov?.inputSize ?? (896, 512)
        return CMVideoDimensions(width: Int32(max(r.width, f.0)), height: Int32(max(r.height, f.1)))
    }
    private func scan() {
        cameras = discovery.devices.filter { Camera.isUsable($0, covering: cover(size)) }.sorted {
            rank($0) == rank($1) ? $0.localizedName < $1.localizedName : rank($0) < rank($1)
        }
        if let selected, cameras.contains(selected) { return }
        selected = cameras.first
    }
    func list() {
        guard !busy, !stopping else { return }
        let previous = selected
        scan()
        guard active, !blocked, !paused, engine != nil else { return }
        guard let d = selected else {
            stop(message: tr("Camera disconnected. Reconnect it and start again."))
            return
        }
        if camera == nil || previous != d { use(d) }
    }
    private func rank(_ d: AVCaptureDevice) -> Int {
        d.deviceType == .builtInWideAngleCamera ? (d.modelID.hasPrefix("UVC") ? 1 : 0) : 2
    }
    func use(_ d: AVCaptureDevice) {
        guard !busy else { return }
        if idle {
            selected = d
            problem = nil
            return
        }
        guard active, let engine else { return }
        running = false
        paused = false
        problem = nil
        renderer?.keepFrame(false)
        camera?.stop()
        camera = nil
        generation += 1
        engine.worker.follow(generation: generation)
        status = tr("Starting camera…")
        pin = nil
        pointer = nil
        range = nil
        value = nil
        focal = "—"
        selected = d
        do {
            let cam = try Camera(
                device: d, aspect: Double(size.width) / Double(size.height), covering: cover(size),
                generation: generation, mailbox: engine.mailbox, metrics: engine.metrics,
                focalPixels: nil, fieldOfView: engine.fov)
            camera = cam
            note("camera start \(size.title)")
            cam.start()
        } catch { stop(message: error.localizedDescription) }
    }
    func togglePause() {
        guard !busy else { return }
        if paused {
            paused = false
            if let selected, cameras.contains(selected) { use(selected) } else { list() }
        } else if running {
            renderer?.keepFrame(true)
            paused = true
            camera?.stop()
            camera = nil
            note("capture stopped")
        }
    }
    func changeSize(_ next: Resolution) { switchTo(model, size: next) }
    func switchTo(_ target: Variant, size requested: Resolution? = nil) {
        guard !busy, !paused, !stopping else { return }
        let next = requested ?? size
        guard target != model || next != size else {
            manager = false
            return
        }
        guard target.available else {
            installed.remove(target)
            modelError = tr("Model files are incomplete. Download again.")
            return
        }
        if idle {
            size = next
            model = target
            manager = false
            modelError = nil
            UserDefaults.standard.set(model.rawValue, forKey: "variant")
            UserDefaults.standard.set(size.function, forKey: "resolution")
            if !blocked { problem = nil }
            list()
            note("standby selection \(model.title) \(size.title)")
            return
        }
        guard active, let old = engine else { return }
        let run = token
        if let selected, !Camera.isUsable(selected, covering: cover(next)) {
            tell(tr("Camera does not support this resolution."))
            return
        }
        manager = false
        modelError = nil
        busy = true
        running = false
        status = tr("Loading %@ · %@…", target.title, next.title)
        camera?.stop()
        camera = nil
        let previous = size
        operation = Task {
            do {
                let (pack, setup, res, restored) = try await Task.detached(priority: .userInitiated) {
                    old.worker.suspend()
                    do {
                        let (p, d, r) = try Engine.prepare(
                            target, preferred: next.function, gpu: old.gpu,
                            existing: target == old.variant ? old.compiled : nil)
                        return (p, d, r, false)
                    } catch {
                        note("switch failed: \(error)")
                        let (p, d, r) = try Engine.prepare(
                            old.variant, preferred: previous.function, gpu: old.gpu, existing: old.compiled)
                        return (p, d, r, true)
                    }
                }.value
                guard active, run == token else {
                    if pack !== old.compiled { pack.discard() }
                    return
                }
                if pack !== old.compiled { old.compiled.discard() }
                var replacement = old
                replacement.compiled = pack
                replacement.sizes = setup.resolutions
                replacement.initial = res
                replacement.variant = restored ? old.variant : target
                old.worker.replace(runner: setup.runner)
                engine = replacement
                model = replacement.variant
                size = res
                count = 0
                stats = Metrics.Snapshot()
                updateDisplay()
                UserDefaults.standard.set(model.rawValue, forKey: "variant")
                UserDefaults.standard.set(res.function, forKey: "resolution")
                note("selected \(model.title) \(size.title), restored=\(restored)")
                if restored {
                    modelError = tr("Switch failed. Restored ") + model.title
                    tell(modelError!)
                }
                busy = false
                if blocked { return }
                if let selected, discovery.devices.contains(selected) { use(selected) } else { list() }
            } catch {
                guard run == token else { return }
                note("error: \(error)")
                stop(message: tr("Failed to load model. Select a model and try again."))
            }
        }
    }
    func calibrate(focus: Bool = false) {
        guard !paused, running, let engine else { return }
        if focus, let selected {
            engine.fov?.forget(selected.uniqueID)
            use(selected)
        }
        engine.worker.recalibrate()
        tell(focus ? tr("Estimating focal length again") : tr("Calibrating colors"))
    }
    func tell(_ text: String) {
        toast?.cancel()
        notice = text
        toast = Task {
            try? await Task.sleep(for: .seconds(1.7))
            if !Task.isCancelled { notice = nil }
        }
    }
    func readPoint() {
        guard var p = pin ?? pointer, running else {
            if value != nil { value = nil }
            return
        }
        if mirror { p.x = 1 - p.x }
        value = renderer?.sample(p)
    }
    private func refresh() {
        guard let engine, !paused, !busy, camera != nil else { return }
        let s = engine.worker.currentStatus()
        let msg = camera?.message
        let isEstimating = msg?.hasPrefix("estimating") == true
        let mayRetry = s.error != nil || (msg != nil && !isEstimating && msg?.hasPrefix("starting") != true)
        if estimating != isEstimating { estimating = isEstimating }
        if retryable != mayRetry { retryable = mayRetry }
        if let error = s.error {
            status = tr("Could not process frame. Try again.\n") + error
            running = false
            return
        }
        if let msg {
            running = false
            if msg.hasPrefix("estimating") {
                status = tr("Estimating focal length  ") + (msg.split(separator: " ").last.map(String.init) ?? "")
            } else if msg.hasPrefix("starting") {
                status = tr("Starting camera…")
            } else {
                status = tr("Camera unavailable. Check connection or retry.")
            }
            return
        }
        guard s.generation == generation, let r = s.depthRange else { return }
        if !running {
            note("first depth frame \(model.title) \(size.title) \(s.focalSource.rawValue)")
            running = true
        }
        if r != range { range = r }
        if let f = s.focalPixels {
            let text = String(format: "%.0f px", f) + (s.focalSource == .estimate ? tr(" (estimated)") : "")
            if focal != text { focal = text }
        }
        stats = engine.metrics.snapshot()
        readPoint()
        if count % 5 == 0 {
            var info = task_vm_info_data_t()
            var n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            let rc = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n)
                }
            }
            if rc == KERN_SUCCESS { memory = Double(info.phys_footprint) / 1e9 }
        }
        count += 1
        if [15, 30, 45].contains(count) {
            note(
                String(
                    format: "display %.1f fps · p50 %.0f ms · p95 %.0f ms", stats.displayedFPS, stats.latencyP50Ms,
                    stats.latencyP95Ms))
        }
    }
    func stop(message: String? = nil) {
        guard active else { return }
        token += 1
        active = false
        stopping = true
        busy = true
        running = false
        paused = false
        status = tr("Releasing resources…")
        ticker?.invalidate()
        ticker = nil
        toast?.cancel()
        notice = nil
        let pending = requesting ? nil : operation
        operation?.cancel()
        operation = nil
        requesting = false
        let closing = camera
        closing?.stop()
        camera = nil
        renderer?.keepFrame(false)
        surface.delegate = nil
        surface.releaseDrawables()
        renderer = nil
        let old = engine
        engine = nil
        range = nil
        value = nil
        pin = nil
        pointer = nil
        stats = Metrics.Snapshot()
        focal = "—"
        memory = 0
        count = 0
        problem = nil
        Task {
            await closing?.waitForStop()
            await pending?.value
            if let old {
                await Task.detached(priority: .userInitiated) {
                    old.worker.shutDown()
                    old.compiled.discard()
                }.value
            }
            surface = MTKView(frame: .zero)
            busy = false
            stopping = false
            problem = message
            list()
            note("standby restored · engine nil · camera nil · view cleared")
        }
    }
    func close() {
        cancelDownload()
        observer?.invalidate()
        stop()
    }
}
