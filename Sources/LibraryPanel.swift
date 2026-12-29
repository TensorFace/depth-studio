import SwiftUI

@MainActor final class Selection: ObservableObject {
    @Published var removal: Variant?
}

struct LibraryPanel: View {
    @ObservedObject var s: Session
    @StateObject private var selection = Selection()
    let accent = Color(red: 0.32, green: 0.89, blue: 0.81)
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("Models")).font(.title2.bold())
                    Text(tr("Depth Pro 2  ·  Core ML  ·  4-frame context")).foregroundStyle(.secondary).font(
                        .callout)
                }
                Spacer()
                Button {
                    s.manager = false
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).help(tr("Close"))
            }
            if !s.ready {
                BaseModels(s: s)
            } else {
                VStack(spacing: 0) {
                    ForEach(Variant.allCases) { v in
                        if v != .s { Divider() }
                        line(v)
                    }
                }.background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                if let message = s.modelError {
                    Text(message).font(.callout).foregroundStyle(.orange).fixedSize(
                        horizontal: false, vertical: true)
                }
                if s.paused { Text(tr("Resume the preview to switch models.")).foregroundStyle(.orange) }
                Text(
                    tr(
                        "On a 16 GB Mac, try S or B. Start at 640 × 360 for larger models. In standby, models load only when you press Start."
                    )
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    ModelLinks()
                    Spacer()
                    Text(tr("Non-commercial research only")).foregroundStyle(.secondary)
                }.font(.caption)
            }
        }.padding(22).frame(width: 490)
            .tint(accent)
            .alert(
                tr("Remove model %@?", selection.removal?.title ?? ""),
                isPresented: Binding(
                    get: { selection.removal != nil }, set: { if !$0 { selection.removal = nil } }),
                presenting: selection.removal
            ) { v in
                Button(tr("Cancel"), role: .cancel) {}
                Button(tr("Remove"), role: .destructive) { s.remove(v) }
            } message: { v in
                Text(tr("This frees %@. You can download it again later.", v.disk))
            }
    }
    func line(_ v: Variant) -> some View {
        let current = s.model == v
        return HStack(spacing: 12) {
            Text(v.title).font(.system(size: 18, weight: .semibold, design: .rounded))
                .frame(width: 42, height: 42).foregroundStyle(current ? accent : Color.primary)
                .background((current ? accent : Color.white).opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 4) {
                Text(v.subtitle).font(.system(size: 13, weight: .medium))
                if s.downloading == v {
                    ProgressView(value: s.progress).progressViewStyle(.linear).frame(width: 140)
                } else {
                    Text(
                        v.disk + (v == .s ? tr(" · Required") : s.installed.contains(v) ? tr(" · Installed") : "")
                    )
                    .foregroundStyle(.secondary).font(.caption).monospacedDigit()
                }
            }
            Spacer()
            if current {
                Label(s.idle ? tr("Selected") : tr("In use"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(accent)
            } else if s.downloading == v {
                Text(s.progress >= 0.999 ? tr("Verifying") : "\(Int(s.progress*100))%").monospacedDigit().font(
                    .caption)
                Button(tr("Cancel")) { s.cancelDownload() }
            } else if s.installed.contains(v) {
                if v != .s {
                    Button {
                        selection.removal = v
                    } label: {
                        Image(systemName: "trash").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain).help(tr("Remove %@", v.title)).disabled(s.busy)
                }
                Button(s.idle ? tr("Select") : tr("Use")) { s.switchTo(v) }.disabled(s.paused || s.busy)
            } else {
                Button {
                    s.download(v)
                } label: {
                    Label(tr("Download"), systemImage: "arrow.down.circle")
                }
                .disabled(s.downloading != nil)
            }
        }.frame(height: 68).padding(.horizontal, 14)
    }
}
