import AVFoundation
import MetalKit
import SwiftUI

let accent = Color(red: 0.32, green: 0.89, blue: 0.81)
let panel = Color(red: 0.093, green: 0.10, blue: 0.12)
private var modes: [String] { [tr("Compare"), tr("Depth"), tr("Overlay")] }
private let symbols = ["rectangle.split.2x1", "square.3.layers.3d", "square.2.layers.3d"]
private let spectrum: [Color] = (0...32).map { n in
    let rgb = turbo(1 - Float(n) / 32)
    return Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
}

final class Delegate: NSObject, NSApplicationDelegate {
    weak var media: MediaSession?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let media, media.progress != nil else { return .terminateNow }
        Task { @MainActor in
            await media.cancelAndWait()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        CompiledPackage.removeAll()
        _exit(0)
    }
}

@main struct DepthStudio: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject private var session = Session()
    @StateObject private var files = MediaSession()
    @AppStorage(Language.preference) private var language = Language.system.rawValue
    var body: some Scene {
        Window("Depth Studio", id: "viewer") {
            StudioRoot(camera: session, files: files, language: language)
                .preferredColorScheme(.dark)
                .onAppear {
                    delegate.media = files
                    session.prepare()
                }
                .onDisappear {
                    files.cancelExport()
                    files.close()
                    session.close()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1120, height: 470)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(tr("Open image or video…")) { files.choose(session) }
                    .keyboardShortcut("o", modifiers: .command).disabled(
                        !session.idle || session.manager || files.progress != nil)
                if files.active {
                    Button(tr("Export current view…")) {
                        files.save(files.video ? .movie : .png, view: files.mode)
                    }
                    .keyboardShortcut("e", modifiers: .command).disabled(!files.canSave)
                    Button(tr("Back to Standby")) { files.close() }.keyboardShortcut(
                        "w", modifiers: [.command, .shift]
                    )
                    .disabled(files.progress != nil)
                }
            }
            CommandMenu(tr("Preview")) {
                if files.active {
                    ForEach(Composition.allCases, id: \.rawValue) { mode in
                        Button(mode.title) { files.mode = mode }.keyboardShortcut(
                            KeyEquivalent(Character(String(mode.rawValue + 1))), modifiers: [])
                    }
                    Divider()
                    Button(tr("Play / pause")) { files.togglePlayback() }.keyboardShortcut(.space, modifiers: [])
                        .disabled(!files.video)
                    Button(tr("Previous frame")) { files.step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                        .disabled(!files.video)
                    Button(tr("Next frame")) { files.step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
                        .disabled(!files.video)
                    Button(tr("Reset Split")) { files.split = 0.5 }.keyboardShortcut("0", modifiers: .command)
                    Button(tr("Clear Pin")) { files.pin = nil }.keyboardShortcut("x", modifiers: [])
                    Toggle(tr("Grayscale"), isOn: $files.gray).keyboardShortcut("g", modifiers: [])
                } else {
                    ForEach(0..<3, id: \.self) { i in
                        Button(modes[i]) { session.mode = i }.keyboardShortcut(
                            KeyEquivalent(Character(String(i + 1))), modifiers: [])
                    }
                    Divider()
                    Button(tr("Models")) { session.manager = true }.keyboardShortcut(
                        "m", modifiers: [.command, .shift])
                    Button(tr("Reset Split")) { session.finishSplit(0.5) }.keyboardShortcut(
                        "0", modifiers: [.command])
                    Button(tr("Start")) { session.start() }.keyboardShortcut(.return, modifiers: .command)
                        .disabled(
                            !session.canStart || session.manager)
                    Button(tr("Stop Preview")) { session.stop() }.keyboardShortcut(".", modifiers: .command)
                        .disabled(
                            !session.active)
                    Button(session.paused ? tr("Resume Preview") : tr("Pause Camera")) { session.togglePause() }
                        .keyboardShortcut(.space, modifiers: []).disabled(!session.running)
                    Button(tr("Calibrate Colors")) { session.calibrate() }.keyboardShortcut("c", modifiers: [])
                        .disabled(!session.running || session.paused)
                    Button(tr("Re-estimate Focal Length")) { session.calibrate(focus: true) }.keyboardShortcut(
                        "f", modifiers: []
                    ).disabled(!session.running || session.paused)
                    Button(tr("Clear Pin")) { session.pin = nil }.keyboardShortcut("x", modifiers: [])
                    Toggle(tr("Mirror"), isOn: $session.mirror).keyboardShortcut("m", modifiers: [])
                    Toggle(tr("Grayscale"), isOn: $session.gray).keyboardShortcut("g", modifiers: [])
                }
            }
        }
    }
}

struct CanvasView: NSViewRepresentable {
    let surface: MTKView
    func makeNSView(context: Context) -> MTKView { surface }
    func updateNSView(_ nsView: MTKView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MTKView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

@MainActor final class ViewerState: ObservableObject {
    @Published var performance = false
    @Published var shortcuts = false
    @Published var activeMode: Int?
    @Published var full = false
    @Published var compact = false
}
struct Viewer: View {
    @ObservedObject var s: Session
    let language: String
    @StateObject private var ui = ViewerState()
    var body: some View {
        VStack(spacing: 0) {
            if s.idle {
                HStack(spacing: 10) {
                    Text("Depth Studio").font(.system(size: 16, weight: .semibold))
                    Circle().fill(.secondary).frame(width: 7, height: 7)
                    Text(tr("Standby")).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    LanguageMenu()
                    Button {
                        s.manager = true
                    } label: {
                        Label(
                            s.downloading == nil ? tr("Models") : tr("Downloading %d%%", Int(s.progress * 100)),
                            systemImage: "cpu")
                    }.buttonStyle(.plain).foregroundStyle(accent)
                    Button {
                        ui.shortcuts.toggle()
                    } label: {
                        Image(systemName: "questionmark.circle").font(.system(size: 16))
                    }
                    .buttonStyle(.plain).help(tr("Help and shortcuts")).popover(isPresented: $ui.shortcuts) {
                        Help()
                    }
                }.padding(.leading, ui.full ? 20 : 90).padding(.trailing, 22).frame(height: 54).background(
                    WindowDrag())
            } else {
                top.frame(height: 60).background(WindowDrag())
            }
            ZStack {
                if s.idle {
                    Standby(s: s).id(language)
                } else {
                    Color.black
                    CanvasView(surface: s.surface).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay { if s.running { Inspect(s: s) } }
                        .opacity(s.running ? 1 : 0)
                    if !s.running { waiting }
                }
                if let notice = s.notice {
                    Text(notice).font(.callout.weight(.medium)).padding(.horizontal, 15).padding(.vertical, 8)
                        .background(.black.opacity(0.8), in: Capsule()).frame(
                            maxHeight: .infinity, alignment: .bottom
                        ).padding(.bottom, 14)
                        .allowsHitTesting(false)
                }
            }
            if !s.idle { footer }
        }
        .foregroundStyle(.white).tint(accent)
        .background(panel).ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 560, minHeight: 320)
        .background(
            GeometryReader { geo in
                Color.clear.onChange(of: geo.size.width, initial: true) { _, w in ui.compact = w < 990 }
            }
        )
        .sheet(isPresented: $s.manager) { LibraryPanel(s: s).preferredColorScheme(.dark) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
            ui.full = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            ui.full = false
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            s.permissionChanged()
        }
    }
    var top: some View {
        ZStack {
            HStack(spacing: 10) {
                if !ui.compact { Text("Depth Studio").font(.system(size: 16, weight: .semibold)).tracking(-0.4) }
                Circle().fill(s.paused ? Color.orange : (s.running ? accent : Color.secondary)).frame(
                    width: 7, height: 7)
                if !ui.compact {
                    Text(s.phase)
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                }
                Spacer()
                if s.running {
                    Button {
                        ui.performance.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform.path.ecg").foregroundStyle(accent)
                            if !ui.compact {
                                Text(
                                    s.running && !s.paused
                                        ? String(format: "%.1f FPS", s.stats.displayedFPS) : "— FPS"
                                )
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                            }
                        }.padding(.vertical, 8).padding(.horizontal, 6).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(tr("Show performance")).popover(isPresented: $ui.performance) {
                        Details(s: s)
                    }
                    Button {
                        s.togglePause()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: s.paused ? "play.fill" : "pause.fill")
                            if !ui.compact { Text(s.paused ? tr("Resume") : tr("Pause")) }
                        }
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.black)
                        .frame(width: ui.compact ? 32 : 73, height: 32).background(accent, in: Capsule())
                        .contentShape(Capsule())
                    }.buttonStyle(.plain).disabled(!s.running).opacity(s.running ? 1 : 0.45).accessibilityLabel(
                        s.paused ? tr("Resume") : tr("Pause")
                    ).help(tr("Press Space to pause or resume"))
                }
                Button {
                    s.stop()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "stop.fill").font(.system(size: 11))
                        if !ui.compact || !s.running { Text(tr("Stop")).fontWeight(.semibold) }
                    }
                    .frame(width: ui.compact && s.running ? 32 : 73, height: 32)
                    .foregroundStyle(Color(red: 1, green: 0.54, blue: 0.50))
                    .background(Color.red.opacity(0.16), in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain).disabled(!s.active).accessibilityLabel(tr("Stop")).help(
                    tr("Stop and release camera and models  ⌘."))
            }.padding(.leading, ui.full ? 20 : 90).padding(.trailing, 18)
            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    Button {
                        s.mode = i
                    } label: {
                        Group {
                            if ui.compact { Text(modes[i]) } else { Label(modes[i], systemImage: symbols[i]) }
                        }.font(.system(size: 13, weight: .medium))
                            .foregroundStyle(s.mode == i ? Color.white : .white.opacity(0.68))
                            .frame(width: ui.compact ? 70 : 94, height: 29)
                            .background(
                                Color.white.opacity(s.mode == i ? 0.16 : ui.activeMode == i ? 0.065 : 0),
                                in: Capsule()
                            )
                            .contentShape(Capsule())
                    }.buttonStyle(.plain).onHover { ui.activeMode = $0 ? i : nil }
                        .accessibilityAddTraits(s.mode == i ? .isSelected : [])
                        .help(modes[i] + "  " + String(i + 1))
                }
            }.padding(3).background(.black.opacity(0.33), in: Capsule())
        }
    }
    var waiting: some View {
        VStack(spacing: 14) {
            if let issue = s.problem {
                Image(systemName: "video.slash").font(.largeTitle).foregroundStyle(.secondary)
                Text(issue).multilineTextAlignment(.center).frame(maxWidth: 480)
                HStack {
                    if s.blocked {
                        Button(tr("Camera Settings")) {
                            if let url = URL(
                                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")
                            {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                    Button(tr("Back to Standby")) { s.stop() }
                }
            } else {
                ProgressView().controlSize(.small)
                Text(s.status).foregroundStyle(.secondary)
                if s.estimating {
                    Text(tr("Keep the lens clear and the scene well lit.")).font(.caption).foregroundStyle(
                        .secondary)
                }
                if s.retryable { Button(tr("Retry")) { if let d = s.selected { s.use(d) } } }
            }
        }
    }
    var footer: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: s.pin == nil ? "scope" : "pin.fill").foregroundStyle(accent)
                if let value = s.value, s.running {
                    Text(s.pin == nil ? tr("Depth estimate") : tr("Pinned depth")).foregroundStyle(.secondary)
                    Text(String(format: "%.2f m", value)).monospacedDigit().fontWeight(.semibold)
                    if s.pin != nil {
                        Button(tr("Clear")) { s.pin = nil }.buttonStyle(.plain).foregroundStyle(accent)
                    }
                } else {
                    Text(ui.compact ? tr("Click to pin") : tr("Hover to inspect depth. Click to pin."))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(near).monospacedDigit()
                Capsule().fill(
                    LinearGradient(
                        colors: s.gray ? [.white, .black] : spectrum, startPoint: .leading, endPoint: .trailing)
                )
                .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 1)).frame(
                    width: ui.compact ? 84 : 170, height: 7)
                Text(far).monospacedDigit()
            }.frame(height: 38).font(.system(size: 12))
            Divider().overlay(.white.opacity(0.05))
            HStack(spacing: ui.compact ? 10 : 16) {
                Button {
                    s.manager = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "cpu")
                        Text((ui.compact ? "" : tr("Model ")) + s.model.title).fontWeight(.semibold)
                        if s.downloading != nil {
                            Text("\(Int(s.progress*100))%").font(.caption.monospacedDigit())
                        }
                    }.padding(.horizontal, 10).frame(height: 28).background(accent.opacity(0.13), in: Capsule())
                        .foregroundStyle(accent)
                }.fixedSize().help(tr("Models  ⇧⌘M"))
                Menu {
                    ForEach(s.cameras, id: \.uniqueID) { d in
                        Button {
                            if d != s.selected { s.use(d) }
                        } label: {
                            if d == s.selected {
                                Label(d.localizedName, systemImage: "checkmark")
                            } else {
                                Text(d.localizedName)
                            }
                        }
                    }
                } label: {
                    tool(ui.compact ? "" : s.selected?.localizedName ?? tr("Select Camera"), "video")
                }
                .frame(maxWidth: ui.compact ? 48 : 182, alignment: .leading).disabled(
                    s.busy || s.paused || s.cameras.isEmpty)
                Menu {
                    ForEach(s.sizes, id: \.function) { r in
                        Button {
                            s.changeSize(r)
                        } label: {
                            if r == s.size { Label(r.title, systemImage: "checkmark") } else { Text(r.title) }
                        }
                    }
                } label: {
                    tool(s.size.title, "rectangle.dashed")
                }
                .fixedSize().disabled(s.busy || s.paused).help(tr("Lower input resolutions improve frame rate"))
                Spacer(minLength: 6)
                Menu {
                    Button(tr("Fit to Window")) { s.fill = false }
                    Button(tr("Fill Window")) { s.fill = true }
                    Divider()
                    ForEach([1.0, 1.25, 1.5, 2.0, 3.0], id: \.self) { n in
                        Button((s.zoom == n ? "✓ " : "") + String(format: "%.3g×", n)) { s.zoom = n }
                    }
                    Divider()
                    Button(tr("Reset Split")) { s.finishSplit(0.5) }.disabled(s.mode != 0)
                    Button(tr("Reset View")) {
                        s.fill = false
                        s.resetZoom()
                        s.finishSplit(0.5)
                    }
                } label: {
                    tool(
                        s.zoom > 1 ? String(format: "%.3g×", s.zoom) : (s.fill ? tr("Fill") : tr("Fit")),
                        "viewfinder")
                }.fixedSize()
                Button {
                    s.mirror.toggle()
                } label: {
                    tool(
                        ui.compact ? "" : tr("Mirror"),
                        "arrow.left.and.right.righttriangle.left.righttriangle.right")
                }
                .foregroundStyle(s.mirror ? accent : Color.white).help(tr("Mirror horizontally  M"))
                Menu {
                    Button(tr("Color")) { s.gray = false }
                    Button(tr("Gray")) { s.gray = true }
                } label: {
                    tool(ui.compact ? "" : (s.gray ? tr("Gray") : tr("Color")), "circle.lefthalf.filled")
                }.fixedSize()
                Menu {
                    Button(tr("Calibrate Colors    C")) { s.calibrate() }
                    Button(tr("Re-estimate Focal Length    F")) { s.calibrate(focus: true) }
                } label: {
                    tool(ui.compact ? "" : tr("Calibrate"), "slider.horizontal.3")
                }.fixedSize().disabled(!s.running || s.paused)
                Button {
                    ui.shortcuts.toggle()
                } label: {
                    Image(systemName: "questionmark.circle").font(.system(size: 16)).foregroundStyle(.secondary)
                }
                .help(tr("Help and shortcuts")).popover(isPresented: $ui.shortcuts) { Help() }
            }.buttonStyle(.plain).menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize(
                horizontal: false, vertical: true
            )
            .frame(height: 51)
        }.padding(.horizontal, 20)
    }
    func tool(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            if !text.isEmpty { Text(text).lineLimit(1).truncationMode(.tail) }

        }.font(.system(size: 13, weight: .medium)).contentShape(Rectangle())
    }
    var near: String { s.range.map { String(format: tr("Near  %.2f m"), $0.lowerBound) } ?? tr("Near") }
    var far: String { s.range.map { String(format: tr("%.2f m  Far"), $0.upperBound) } ?? tr("Far") }
}

struct WindowDrag: View {
    var body: some View { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) }
}

@MainActor final class DragOrigin: ObservableObject {
    var pan: CGPoint?
    @Published var hot = false
}
struct Inspect: View {
    @ObservedObject var s: Session
    @StateObject private var drag = DragOrigin()
    var body: some View {
        GeometryReader { proxy in
            let l = s.layout(proxy.size)
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let p): if s.pin == nil { hover(p, l) }
                        case .ended:
                            s.pointer = nil
                            s.readPoint()
                        }
                    }
                    .onTapGesture { p in
                        hover(p, l)
                        s.pin = s.pin == nil ? s.pointer : nil
                        s.readPoint()
                    }
                    .gesture(
                        DragGesture(minimumDistance: 4).onChanged { g in
                            if drag.pan == nil { drag.pan = s.pan }
                            let right = l.paired && g.startLocation.x >= l.pane(false).maxX
                            let frame = l.image(right)
                            let box = l.pane(right)
                            let dx = (frame.width - box.width) / 2
                            let dy = (frame.height - box.height) / 2
                            let start = drag.pan ?? .zero
                            s.pan = CGPoint(
                                x: dx > 0.1 ? min(1, max(-1, start.x + g.translation.width / dx)) : start.x,
                                y: dy > 0.1 ? min(1, max(-1, start.y + g.translation.height / dy)) : start.y)
                            if s.pin == nil { hover(g.location, s.layout(proxy.size)) }
                        }.onEnded { _ in drag.pan = nil })
                Group {
                    badge(l.paired ? tr("Original") : s.mode == 2 ? tr("Overlay") : tr("Depth"))
                    if l.paired { badge(tr("Depth")).offset(x: l.pane(false).maxX) }
                    if let p = s.pin ?? s.pointer {
                        marker(p, l, false)
                        if l.paired { marker(p, l, true) }
                    }
                }.allowsHitTesting(false)
                if l.paired {
                    ZStack {
                        Rectangle().fill(drag.hot ? accent : Color.white.opacity(0.66)).frame(
                            width: drag.hot ? 2 : 1)
                        Image(systemName: "chevron.left.chevron.right").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(drag.hot ? Color.black : .white)
                            .frame(width: 31, height: 34).background(
                                drag.hot ? accent : Color.black.opacity(0.78), in: Capsule()
                            )
                            .overlay(Capsule().stroke(.white.opacity(0.35)))
                    }.frame(width: 36, height: proxy.size.height).contentShape(Rectangle())
                        .onHover { over in
                            drag.hot = over
                            if over {
                                NSCursor.resizeLeftRight.push()
                                s.pointer = nil
                                s.readPoint()
                            } else {
                                NSCursor.pop()
                            }
                        }
                        .onDisappear {
                            if drag.hot {
                                NSCursor.pop()
                                drag.hot = false
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 2, coordinateSpace: .named("canvas"))
                                .onChanged { g in
                                    s.split = max(0.15, min(0.85, g.location.x / max(proxy.size.width, 1)))
                                }
                                .onEnded { _ in s.finishSplit(s.split) }
                        )
                        .onTapGesture(count: 2) { s.finishSplit(0.5) }
                        .accessibilityLabel(tr("Comparison divider")).help(
                            tr("Drag to resize. Double-click to split evenly.")
                        )
                        .accessibilityAdjustableAction { direction in
                            s.finishSplit(s.split + (direction == .increment ? 0.05 : -0.05))
                        }
                        .position(x: l.pane(false).maxX, y: proxy.size.height / 2)
                }
            }.coordinateSpace(name: "canvas").clipped()
        }
    }
    func hover(_ point: CGPoint, _ l: Viewport) {
        s.hoverRight = l.paired && point.x >= l.pane(false).maxX
        s.pointer = l.source(point)
        s.readPoint()
    }
    @ViewBuilder func marker(_ p: CGPoint, _ l: Viewport, _ right: Bool) -> some View {
        if let pt = l.screen(p, right: right) {
            Circle().strokeBorder(s.pin == nil ? .white : accent, lineWidth: 2)
                .frame(width: 18, height: 18).overlay(Circle().fill(.white).frame(width: 4, height: 4))
                .shadow(color: .black, radius: 2).position(pt)
            if let v = s.value, right == s.hoverRight || !l.paired {
                let box = l.pane(right)
                Text(String(format: "≈ %.2f m", v)).monospacedDigit().font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.80), in: Capsule())
                    .position(
                        x: max(box.minX + 48, min(box.maxX - 48, pt.x)), y: pt.y < 48 ? pt.y + 30 : pt.y - 30)
            }
        }
    }
    func badge(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 9).padding(.vertical, 5).background(.black.opacity(0.50), in: Capsule())
            .padding(12)
    }
}

struct Details: View {
    @ObservedObject var s: Session
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(s.paused ? tr("Before pause") : tr("Live performance")).font(.headline)
            row(tr("Model"), "Depth Pro 2 " + s.model.title + " · W4")
            row(tr("App memory"), String(format: "%.2f GB", s.memory))
            row(tr("Input resolution"), s.size.title)
            row(tr("Focal length"), s.focal)
            Divider()
            row(tr("Camera input"), String(format: "%.1f FPS", s.stats.cameraFPS))
            row(tr("Inference"), String(format: "%.1f FPS", s.stats.processedFPS))
            row(tr("Display"), String(format: "%.1f FPS", s.stats.displayedFPS))
            row(
                tr("Latency  P50 / P95"),
                String(format: "%.0f / %.0f ms", s.stats.latencyP50Ms, s.stats.latencyP95Ms))
            Text(tr("Last 2 seconds")).font(.caption).foregroundStyle(.secondary)
        }.padding(20).frame(width: 300)
    }
    func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
    }
}

struct Help: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Using Depth Studio")).font(.headline)
            Text(
                tr(
                    "Hover over the image to estimate depth along the camera axis. Click to pin a point or click again to clear it. Values are approximate."
                ))
            Divider()
            Text(
                tr(
                    "Drag the divider to resize or double-click to reset. Use the view menu to fill or zoom, then drag to pan."
                ))
            key(tr("Models / Reset split"), "⇧⌘ M / ⌘ 0")
            key(tr("Compare / Depth / Overlay"), "1 / 2 / 3")
            key(tr("Start / Stop"), "⌘ ↩ / ⌘ .")
            key(tr("Pause / Resume"), tr("Space"))
            key(tr("Calibrate / Estimate focus"), "C / F")
            key(tr("Mirror / Gray / Clear pin"), "M / G / X")
            key(tr("Quit"), "⌘ Q")
            Divider()
            Text(tr("Frames stay on this Mac and are never saved or uploaded. Pause to inspect the last frame."))
                .foregroundStyle(.secondary)
            Text(
                tr(
                    "Depth Pro 2 · Core ML\nModels are for non-commercial scientific research and academic development only."
                )
            ).font(.caption).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true).padding(20).frame(width: 330)
    }
    func key(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(keys).font(.system(.callout, design: .monospaced)).foregroundStyle(accent)
        }
    }
}

private struct LanguageMenu: View {
    @AppStorage(Language.preference) private var language = Language.system.rawValue
    var body: some View {
        Menu {
            ForEach(Language.allCases, id: \.rawValue) { option in
                Button {
                    language = option.rawValue
                } label: {
                    if language == option.rawValue {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            Image(systemName: "globe")
        }
        .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
        .accessibilityLabel(tr("Language")).help("Language · 语言")
    }
}
