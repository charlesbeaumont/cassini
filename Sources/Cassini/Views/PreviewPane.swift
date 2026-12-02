import SwiftUI

struct PreviewPane: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        let p = session.current
        let showJPEG = session.comparing && session.previewIsRender
        VStack(alignment: .leading, spacing: 0) {
            if let p { TitleRow(photo: p, showJPEG: showJPEG) }
            if let banner = session.banner { BannerRow(text: banner) }
            ZStack {
                if let p, let img = showJPEG ? DevelopSession.loadJPEG(p) : session.preview {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                        .overlay(alignment: .topTrailing) {
                            if session.isRendering && !showJPEG {
                                ProgressView()
                                    .controlSize(.small)
                                    .padding(8)
                                    .background(.regularMaterial, in: Circle())
                                    .padding(10)
                                    .help(session.engineKind == "camera" ? "Rendering on the camera…" : "Rendering…")
                            }
                        }
                } else if p == nil {
                    EmptyState(icon: "photo.on.rectangle", text: session.photos.isEmpty ? "No RAF or JPG files in this folder" : "No photos in this list")
                }
                if session.showSummary { SummaryCard() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 28)
            .padding(.bottom, 12)
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    if let err = session.previewError {
                        Text(err).font(.callout).foregroundStyle(.red)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.regularMaterial, in: Capsule())
                    }
                    if let t = session.toast {
                        Label(t.text, systemImage: t.icon)
                            .font(.callout)
                            .labelStyle(TintedIconLabel(tint: ToastStyle.color(t.tint)))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(.regularMaterial, in: Capsule())
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.bottom, 24)
            }
            .animation(.easeOut(duration: 0.2), value: session.toast)
        }
    }
}

/// Things' list header: a round checkbox, a big title, the details in grey.
struct TitleRow: View {
    @Environment(DevelopSession.self) private var session
    let photo: Photo
    let showJPEG: Bool

    var body: some View {
        let entry = session.entry(of: photo)
        HStack(alignment: .top, spacing: 12) {
            StatusCheckbox(status: entry?.status ?? .pending) {
                if (entry?.status ?? .pending) == .pending { session.approve() } else { session.undoDecision() }
            }
            .padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(photo.stem).font(.system(size: 24, weight: .bold))
                Text(subtitle(entry)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 28)
        .padding(.top, 40)
        .padding(.bottom, 16)
    }

    private func subtitle(_ e: ReviewEntry?) -> String {
        if showJPEG { return "Camera JPEG — release Space to see the look" }
        var parts: [String] = []
        let look = session.currentLook
        let ev = session.draft.adjustments.exposure
        parts.append(look.slot == 0 ? (ev == 0 ? "As shot" : "As shot, re-rendered") : "\(look.label) \(look.name)")
        if ev != 0 { parts.append(EV.label(ev)) }
        if let e, e.status != .pending {
            parts.append(StatusStyle.title(e))
            if let err = e.error { parts.append(err) }
        }
        parts.append([photo.jpeg != nil ? "JPG" : nil, photo.raf != nil ? "RAF" : nil].compactMap { $0 }.joined(separator: "+"))
        return parts.joined(separator: "  ·  ")
    }
}

/// The circle from Things: empty while to do, filled when decided. Click to approve / undo.
struct StatusCheckbox: View {
    let status: ReviewStatus
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(status == .pending ? Color.secondary.opacity(0.6) : StatusStyle.color(status))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .help(status == .pending ? "Approve (⏎)" : "Undo (U)")
    }

    private var icon: String {
        switch status {
        case .pending: "circle"
        case .approved: "checkmark.circle.fill"
        case .keptJPEG: "checkmark.circle"
        case .rejected: "xmark.circle.fill"
        }
    }
}

struct BannerRow: View {
    @Environment(DevelopSession.self) private var session
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(text).font(.callout).lineLimit(2)
            Spacer()
            Button { session.dismissBanner() } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
    }
}

struct EmptyState: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 48, weight: .light)).foregroundStyle(.tertiary)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

struct TintedIconLabel: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.icon.foregroundStyle(tint); configuration.title }
    }
}

enum StatusStyle {
    static func color(_ s: ReviewStatus) -> Color {
        switch s {
        case .pending: .secondary
        case .approved: .green
        case .keptJPEG: .teal
        case .rejected: .secondary
        }
    }

    static func title(_ e: ReviewEntry) -> String {
        switch e.status {
        case .pending: "To do"
        case .approved: e.output == nil && e.error == nil ? "Approved, rendering…" : "Approved"
        case .keptJPEG: "Kept camera JPEG"
        case .rejected: "Rejected"
        }
    }
}

enum ToastStyle {
    static func color(_ t: Toast.Tint) -> Color {
        switch t {
        case .approved: .green
        case .kept: .teal
        case .rejected: .secondary
        }
    }
}

/// Shown when every photo in the folder has a decision. Calm, like Things' empty lists.
struct SummaryCard: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        let t = session.tally
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 48)).foregroundStyle(.green)
            Text("All done").font(.title2.weight(.semibold))
            Text("\(t.approved) approved · \(t.kept) kept as JPEG · \(t.rejected) rejected"
                 + (session.fullPending > 0 ? "\nFinishing \(session.fullPending) render\(session.fullPending == 1 ? "" : "s")…" : ""))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Show Developed Photos") { session.revealDeveloped() }
                    .buttonStyle(.borderedProminent)
                Button("Keep Reviewing") { session.showSummary = false }
                    .buttonStyle(.bordered)
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.top, 4)
        }
        .padding(.horizontal, 36).padding(.vertical, 28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.2), radius: 24, y: 8)
    }
}
