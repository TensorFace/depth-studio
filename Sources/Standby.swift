import AVFoundation
import SwiftUI

struct Standby: View {
    @ObservedObject var s: Session
    @EnvironmentObject var files: MediaSession
    private let accent = Color(red: 0.32, green: 0.89, blue: 0.81)
    var body: some View {
        GeometryReader { geo in
            let short = geo.size.height < 400
            let width = min(610, geo.size.width - 48)
            ZStack {
                RadialGradient(
                    colors: [
                        Color(red: 0.075, green: 0.16, blue: 0.19), Color(red: 0.053, green: 0.062, blue: 0.08),
                    ],
                    center: UnitPoint(x: 0.5, y: 0.25), startRadius: 0, endRadius: max(270, geo.size.height * 0.85)
                )
                VStack(spacing: short ? 13 : 22) {
                    VStack(spacing: short ? 6 : 9) {
                        if !short && s.problem == nil {
                            Image(nsImage: NSApp.applicationIconImage)
                                .resizable().interpolation(.high).frame(width: 82, height: 82)
                                .accessibilityHidden(true)
                        }
                        Text(tr("Depth preview")).font(.system(size: short ? 21 : 25, weight: .semibold))
                        Text(
                            s.ready
                                ? tr("Drop an image or video here, or start the camera.")
                                : tr("Download S and the focal length model to begin (148 MB).")
                        ).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    if !s.ready {
                        BaseModels(s: s)
                    } else {
                        HStack(spacing: 0) {
                            choice(
                                tr("Camera"),
                                s.selected?.localizedName ?? (s.canStart ? tr("System default") : tr("No camera")),
                                "video"
                            ) {
                                ForEach(s.cameras, id: \.uniqueID) { camera in
                                    Button {
                                        s.use(camera)
                                    } label: {
                                        if camera == s.selected {
                                            Label(camera.localizedName, systemImage: "checkmark")
                                        } else {
                                            Text(camera.localizedName)
                                        }
                                    }
                                }
                            }.frame(width: width * 0.38).disabled(s.cameras.isEmpty)
                            Divider().frame(height: 33)
                            choice(tr("Model"), "Depth Pro 2 " + s.model.title, "cpu") {
                                ForEach(Variant.allCases.filter { s.installed.contains($0) }) { m in
                                    Button {
                                        s.switchTo(m)
                                    } label: {
                                        if m == s.model {
                                            Label("Depth Pro 2 " + m.title, systemImage: "checkmark")
                                        } else {
                                            Text("Depth Pro 2 " + m.title)
                                        }
                                    }
                                }
                                Divider()
                                Button(tr("Manage Models…")) { s.manager = true }
                            }
                            .frame(width: width * 0.33)
                            Divider().frame(height: 33)
                            choice(tr("Resolution"), s.size.title, "rectangle.dashed") {
                                ForEach(s.sizes, id: \.function) { res in
                                    Button {
                                        s.changeSize(res)
                                    } label: {
                                        if res == s.size {
                                            Label(res.title, systemImage: "checkmark")
                                        } else {
                                            Text(res.title)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(width: width, height: short ? 58 : 68)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 15))
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.10)))
                        if let issue = s.problem {
                            HStack {
                                Text(issue).lineLimit(2).foregroundStyle(.orange).font(.callout)
                                if s.blocked {
                                    Button(tr("Camera Settings")) {
                                        if let url = URL(
                                            string:
                                                "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
                                        ) {
                                            NSWorkspace.shared.open(url)
                                        }
                                    }
                                }
                            }.frame(maxWidth: width)
                        }
                        HStack(spacing: 10) {
                            launch(tr("Start camera"), "video.fill", primary: true) { s.start() }
                                .disabled(!s.canStart).opacity(s.canStart ? 1 : 0.45).help(tr("Start  ⌘↩"))
                            launch(tr("Open image"), "photo") { files.choose(s, kind: .image) }
                            launch(tr("Open video"), "film") { files.choose(s, kind: .video) }
                        }.frame(width: width)

                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
    private func launch(_ text: String, _ symbol: String, primary: Bool = false, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            Label(text, systemImage: symbol).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                .foregroundStyle(primary ? Color.black : Color.white)
                .frame(maxWidth: .infinity, minHeight: 43)
                .background(primary ? accent : Color.white.opacity(0.10), in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }
    private func choice<Items: View>(
        _ title: String, _ value: String, _ icon: String,
        @ViewBuilder items: () -> Items
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            Menu(value, content: items)
                .menuStyle(.borderlessButton).menuIndicator(.visible)
                .font(.system(size: 13, weight: .medium)).lineLimit(1)
                .accessibilityLabel(title + ", " + value)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
    }
}

struct BaseModels: View {
    @ObservedObject var s: Session
    var body: some View {
        VStack(spacing: 10) {
            Text(
                tr(
                    "Read the Apple model license before downloading or using models. Non-commercial scientific research and academic development only. No product development or commercial use."
                )
            )
            .multilineTextAlignment(.center).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                ModelLinks()
                if s.downloading != nil {
                    ProgressView(value: s.progress).frame(width: 92)
                    Text("\(Int(s.progress*100))%").monospacedDigit()
                    Button(tr("Cancel")) { s.cancelDownload() }
                } else {
                    Button(tr("Get Models")) { s.download(.s) }.buttonStyle(.borderedProminent).tint(
                        Color(red: 0.32, green: 0.89, blue: 0.81)
                    ).foregroundStyle(.black)
                }
            }
            if let error = s.modelError { Text(error).font(.caption).lineLimit(2).foregroundStyle(.orange) }
        }.frame(maxWidth: 450)
    }
}

struct ModelLinks: View {
    var body: some View {
        Link(
            tr("Model license"),
            destination: URL(
                string:
                    "https://github.com/apple-aiml-research/ml-depth-pro-2/blob/aa389cbb0b74341664ed663a0966c859905cd6c0/LICENSE_MODEL"
            )!)
        Link(tr("Model source"), destination: URL(string: "https://huggingface.co/apple/DepthPro2-coreml")!)
    }
}
