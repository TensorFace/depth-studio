import SwiftUI
import UniformTypeIdentifiers

struct StudioRoot: View {
    @ObservedObject var camera: Session
    @ObservedObject var files: MediaSession
    let language: String
    var body: some View {
        ZStack {
            if files.active {
                FileViewer(files: files, camera: camera)
            } else {
                Viewer(s: camera, language: language).environmentObject(files)
            }
            if files.targeted {
                RoundedRectangle(cornerRadius: 14).fill(accent.opacity(0.12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14).strokeBorder(
                            accent, style: StrokeStyle(lineWidth: 3, dash: [7]))
                    )
                    .padding(8).allowsHitTesting(false)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $files.targeted) { providers in
            guard let provider = providers.first else { return false }
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                let url = data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                Task { @MainActor in
                    if let url {
                        files.open(url, camera)
                    } else {
                        files.error = tr("Choose a local image or video file.")
                    }
                }
            }
            return true
        }
        .onOpenURL { files.open($0, camera) }
        .alert(
            tr("File operation failed"),
            isPresented: Binding(get: { files.error != nil }, set: { if !$0 { files.error = nil } })
        ) {
            Button(tr("OK")) { files.error = nil }
        } message: {
            Text(files.error ?? "")
        }
    }
}

@MainActor final class FileViewState: ObservableObject {
    @Published var full = false
    @Published var drag: Double?
}

struct FileViewer: View {
    @ObservedObject var files: MediaSession
    @ObservedObject var camera: Session
    @StateObject private var ui = FileViewState()
    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                Color.black
                if let frame = files.frame {
                    FileCanvas(files: files, frame: frame)
                } else {
                    VStack(spacing: 14) {
                        ProgressView().controlSize(.small)
                        Text(tr("Preparing depth…")).font(.headline)
                        Text("Depth Pro 2 \(camera.model.title)  ·  \(camera.size.title)").foregroundStyle(
                            .secondary)
                        Button(tr("Cancel")) { files.close() }
                    }
                }
                if let p = files.progress {
                    Color.black.opacity(0.6)
                    VStack(spacing: 14) {
                        Text(tr("Exporting %d%%", Int(p * 100))).font(.headline).monospacedDigit()
                        ProgressView(value: p).frame(width: 240).tint(accent)
                        Button(tr("Cancel")) { files.cancelExport() }
                    }.padding(22).background(panel, in: RoundedRectangle(cornerRadius: 15))
                } else if let saved = files.saved {
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
                        Text(saved.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Button(tr("Show in Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([saved])
                            files.dismissSaved()
                        }
                        .foregroundStyle(accent)
                        Button {
                            files.dismissSaved()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                    }.buttonStyle(.plain).padding(12).background(panel, in: Capsule()).padding(12)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            if let frame = files.frame {
                if files.video { Transport(files: files).disabled(files.progress != nil) }
                Divider()
                footer(frame).disabled(files.progress != nil)
            }
        }
        .frame(minWidth: 560, minHeight: 320)
        .foregroundStyle(.white).background(panel).tint(accent).ignoresSafeArea(.container, edges: .top)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
            ui.full = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            ui.full = false
        }
    }
    var header: some View {
        HStack(spacing: 12) {
            Button {
                files.close()
            } label: {
                Image(systemName: "chevron.left").frame(width: 28, height: 30).background(
                    .white.opacity(0.08), in: Capsule())
            }
            .help(tr("Back to Standby")).disabled(files.progress != nil)
            Text(files.url?.lastPathComponent ?? "").lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                ForEach(Composition.allCases, id: \.rawValue) { mode in
                    Button {
                        files.mode = mode
                    } label: {
                        Text(mode.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            .frame(width: 68, height: 28)
                            .background(.white.opacity(files.mode == mode ? 0.17 : 0), in: Capsule())
                    }
                }
            }.padding(3).background(.black.opacity(0.33), in: Capsule()).disabled(files.progress != nil)
            Menu {
                if files.video {
                    Section(tr("Video · MP4 without audio")) {
                        Button(tr("Depth video")) { files.save(.movie, view: .depth) }
                        Button(tr("Side-by-side video")) { files.save(.movie, view: .compare) }
                        Button(tr("Overlay video")) { files.save(.movie, view: .overlay) }
                    }
                }
                Section(files.video ? tr("Current frame · PNG") : tr("Image · PNG")) {
                    Button(tr("Depth map")) { files.save(.png, view: .depth) }
                    Button(tr("Depth in mm · 16-bit")) { files.save(.metric, view: .depth) }
                    Button(tr("Side by side")) { files.save(.png, view: .compare) }
                    Button(tr("Overlay")) { files.save(.png, view: .overlay) }
                }
            } label: {
                Label(tr("Export"), systemImage: "square.and.arrow.up")
            }
            .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
            .padding(.vertical, 7).padding(.horizontal, 10).background(accent.opacity(0.14), in: Capsule())
            .disabled(!files.canSave)
        }.buttonStyle(.plain).padding(.leading, ui.full ? 14 : 86).padding(.trailing, 16).frame(height: 56)
            .background(WindowDrag())
    }

    func footer(_ frame: DepthFrame) -> some View {
        HStack(spacing: 12) {
            Menu {
                ForEach(Variant.allCases.filter { camera.installed.contains($0) }) { variant in
                    Button("Depth Pro 2 " + variant.title) {
                        if let url = files.url, variant != camera.model {
                            camera.switchTo(variant)
                            files.open(url, camera)
                        }
                    }
                }
            } label: {
                Label(camera.model.title, systemImage: "cpu")
            }
            .help(tr("Model"))
            Menu {
                ForEach(camera.sizes, id: \.function) { size in
                    Button(size.title) {
                        if let url = files.url, size != camera.size {
                            camera.changeSize(size)
                            files.open(url, camera)
                        }
                    }
                }
            } label: {
                Text(camera.size.title)
            }
            .help(tr("Resolution"))
            Spacer(minLength: 2)
            if let point = files.pin ?? files.cursor, let depth = frame.sample(point) {
                Label(String(format: "≈ %.2f m", depth), systemImage: files.pin == nil ? "scope" : "pin.fill")
                    .fontWeight(.semibold).monospacedDigit()
                if files.pin != nil { Button(tr("Clear")) { files.pin = nil }.foregroundStyle(accent) }
            } else {
                ViewThatFits {
                    Text(tr("Click to pin")).foregroundStyle(.secondary)
                    Image(systemName: "scope")
                }
            }
            Spacer(minLength: 2)
            Menu {
                Button(tr("Color")) { files.gray = false }
                Button(tr("Grayscale")) { files.gray = true }
            } label: {
                Label(files.gray ? tr("Gray") : tr("Color"), systemImage: "circle.lefthalf.filled")
            }
        }.font(.callout).buttonStyle(.plain).menuStyle(.borderlessButton).menuIndicator(.visible)
            .padding(.horizontal, 16).frame(height: 43)
    }
}

private struct Transport: View {
    @ObservedObject var files: MediaSession
    @StateObject private var ui = FileViewState()
    func stamp(_ secs: Double) -> String {
        let cs = Int((secs * 100).rounded())
        return String(format: "%02d:%02d.%02d", cs / 6000, cs / 100 % 60, cs % 100)
    }
    var body: some View {
        let timeline = files.timeline
        let position = min(timeline.count - 1, Int(ui.drag ?? Double(files.index)))
        HStack(spacing: 10) {
            Button {
                files.step(-1)
            } label: {
                Image(systemName: "backward.frame.fill").frame(width: 22, height: 28)
            }
            .help(tr("Previous frame")).disabled(files.index == 0)
            Button {
                files.togglePlayback()
            } label: {
                Image(systemName: files.playing ? "pause.fill" : "play.fill")
                    .foregroundStyle(.black).frame(width: 32, height: 32).background(accent, in: Circle())
            }.help(tr("Play / pause"))
            Button {
                files.step(1)
            } label: {
                Image(systemName: "forward.frame.fill").frame(width: 22, height: 28)
            }
            .help(tr("Next frame")).disabled(files.index >= timeline.count - 1)
            Text(stamp(timeline.time(position).seconds)).monospacedDigit()
            Slider(
                value: Binding(get: { ui.drag ?? Double(files.index) }, set: { ui.drag = $0.rounded() }),
                in: 0...Double(max(1, timeline.count - 1))
            ) { editing in
                if editing {
                    files.pause()
                } else if let drag = ui.drag {
                    files.seek(to: Int(drag))
                    ui.drag = nil
                }
            }.disabled(timeline.count == 1).accessibilityLabel(tr("Video position"))
            Text(stamp(timeline.duration)).monospacedDigit().foregroundStyle(.secondary)
            if files.seeking { ProgressView().controlSize(.mini) }
            Text("\(position+1) / \(timeline.count)").monospacedDigit().foregroundStyle(accent)
        }.font(.system(size: 11, weight: .medium)).buttonStyle(.plain).padding(.horizontal, 16).frame(height: 46)
    }
}

private struct FileCanvas: View {
    @ObservedObject var files: MediaSession
    let frame: DepthFrame
    var body: some View {
        GeometryReader { geo in
            let compare = files.mode == .compare
            let layout = Viewport(
                canvas: geo.size, ratio: CGFloat(frame.width) / CGFloat(frame.height),
                split: compare ? files.split : 1,
                fill: false, zoom: 1, offset: .zero)
            ZStack(alignment: .topLeading) {
                Color.black
                if compare {
                    pane(layout, right: false)
                    pane(layout, right: true)
                } else {
                    pane(layout, right: false)
                }
                if let point = files.pin ?? files.cursor {
                    ForEach(compare ? [false, true] : [false], id: \.self) { right in
                        if let target = layout.screen(point, right: right) {
                            Circle().strokeBorder(files.pin != nil ? accent : Color.white, lineWidth: 2)
                                .frame(width: 17, height: 17).shadow(radius: 2).position(target).allowsHitTesting(
                                    false)
                        }
                    }
                }
                if compare {
                    Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: geo.size.height)
                        .overlay {
                            Image(systemName: "chevron.left.chevron.right").font(.caption).padding(7).background(
                                .black.opacity(0.75), in: Circle()
                            ).fixedSize()
                        }
                        .frame(width: 26).contentShape(Rectangle())
                        .onTapGesture(count: 2) { files.split = 0.5 }
                        .gesture(
                            DragGesture(minimumDistance: 2, coordinateSpace: .named("media"))
                                .onChanged {
                                    files.split = min(0.85, max(0.15, $0.location.x / max(1, geo.size.width)))
                                }
                        )
                        .help(tr("Drag to resize. Double-click to split evenly."))
                        .position(x: geo.size.width * files.split, y: geo.size.height / 2)
                }
            }.coordinateSpace(name: "media")
                .onContinuousHover { event in
                    if case .active(let location) = event {
                        files.cursor = layout.source(location)
                    } else {
                        files.cursor = nil
                    }
                }
        }
    }

    func pane(_ layout: Viewport, right: Bool) -> some View {
        let r = layout.image(right)
        let original = files.mode == .compare && !right
        let depth = files.gray ? frame.gray : frame.color
        return ZStack(alignment: .topLeading) {
            if original || files.mode == .overlay {
                Image(decorative: frame.original, scale: 1).resizable()
            }
            if !original {
                Image(decorative: depth, scale: 1).resizable().opacity(files.mode == .overlay ? 0.55 : 1)
            }
            if files.mode == .compare {
                Text(original ? tr("Original") : tr("Depth")).font(.caption.weight(.semibold))
                    .padding(.horizontal, 9).padding(.vertical, 5).background(.black.opacity(0.56), in: Capsule())
                    .padding(9)
            }
        }
        .frame(width: r.width, height: r.height)
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { location in
            files.pin = files.pin == nil ? CGPoint(x: location.x / r.width, y: location.y / r.height) : nil
        }
        .position(x: r.midX, y: r.midY)
    }
}
