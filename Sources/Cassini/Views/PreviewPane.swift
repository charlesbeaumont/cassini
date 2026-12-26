import SwiftUI

/// The toolbar's one main action, at the end of a day: Send to Photos.
struct SendButton: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        if let day = session.day, !session.isSent(day) {
            let t = session.tally(day)
            Button { session.sender.ask(day, session: session) } label: {
                Label(t.kept > 0 ? "Send \(t.kept) to Photos" : "Send to Photos", systemImage: "photo.on.rectangle.angled")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.glassProminent)
            .disabled((t.pending > 0 && !session.isAllPhotos) || (t.kept == 0 && t.rejected == 0))
            .help(session.isAllPhotos
                  ? "Send every decided photo; undecided ones stay for later"
                  : t.pending > 0 ? "Decide the remaining \(t.pending) first (⏎ keep, X reject)" : "Add the kept photos to Photos as RAW+JPEG")
        }
    }
}

/// The window's title and the line under it: which day, and how far along it is.
enum DayTitle {
    @MainActor static func title(_ session: DevelopSession) -> String {
        session.day.map { session.isAllPhotos ? "All Photos" : DayFormat.longTitle($0) } ?? "Cassini"
    }

    @MainActor static func progress(_ session: DevelopSession) -> String {
        guard let day = session.day else { return "" }
        let t = session.tally(day)
        if session.isSent(day) { return "\(t.sent) photo\(t.sent == 1 ? "" : "s") in Photos" }
        var parts: [String] = []
        if t.pending > 0 { parts.append("\(t.pending) to decide") }
        if t.kept > 0 { parts.append("\(t.kept) kept") }
        if t.rejected > 0 { parts.append("\(t.rejected) rejected") }
        if t.sent > 0 { parts.append("\(t.sent) in Photos") }
        if (t.pending == 0 || session.isAllPhotos) && t.kept + t.rejected > 0 { parts.append("ready to send") }
        return parts.joined(separator: " · ")
    }
}

struct PreviewPane: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        let p = session.current
        let showJPEG = session.comparing && session.previewIsRender
        VStack(spacing: 10) {
            ZStack {
                if let p, let img = showJPEG ? session.original(p) : session.preview {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                        .opacity(session.status(of: p) == .rejected ? 0.45 : 1)
                        .overlay(alignment: .topTrailing) {
                            if session.isRendering && !showJPEG {
                                ProgressView()
                                    .controlSize(.small)
                                    .padding(8)
                                    .glassEffect(.regular, in: .circle)
                                    .padding(10)
                                    .help(session.engineKind == "camera" ? "Rendering on the camera…" : "Rendering…")
                            }
                        }
                } else if p == nil {
                    NothingShown()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let p { DecisionBar(photo: p, showJPEG: showJPEG) }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .overlay(alignment: .bottom) {
            GlassEffectContainer(spacing: 8) { VStack(spacing: 8) {
                if let banner = session.banner { BannerRow(text: banner) }
                if let err = session.previewError {
                    Text(err).font(.callout).foregroundStyle(.red)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glassEffect(.regular, in: .capsule)
                }
                if let t = session.toast {
                    Label(t.text, systemImage: t.icon)
                        .font(.callout)
                        .labelStyle(TintedIconLabel(tint: ToastStyle.color(t.tint)))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glassEffect(.regular, in: .capsule)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            } }
            .padding(.bottom, 68)
        }
        .animation(.easeOut(duration: 0.2), value: session.toast)
    }
}

/// The filter lets nothing through.
private struct NothingShown: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        let kept = session.day.map { session.tally($0).kept } ?? 0
        VStack(spacing: 16) {
            switch session.filter {
            case .all: EmptyState(icon: "photo.on.rectangle", text: "No photos on this day")
            case .undecided: EmptyState(icon: "checkmark.circle", text: "Everything is decided")
            case .kept: EmptyState(icon: "photo.on.rectangle", text: "No kept photos")
            case .rejected: EmptyState(icon: "photo.on.rectangle", text: "No rejected photos")
            }
            if session.filter == .undecided, kept > 0 {
                Button("Review \(kept) Kept") { session.setFilter(.kept) }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
            }
        }
    }
}

/// Under the photo: Reject, what you're looking at, Keep. It's here and not in the panel, so hiding the panel leaves
/// everything you need to go through the photos.
struct DecisionBar: View {
    @Environment(DevelopSession.self) private var session
    let photo: Photo
    let showJPEG: Bool

    var body: some View {
        let status = session.status(of: photo)
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                if status != .sent {
                    Button { status == .rejected ? session.undoDecision() : session.reject() } label: {
                        Label(status == .rejected ? "Rejected" : "Reject", systemImage: "xmark").frame(minWidth: 84)
                    }
                    .buttonStyle(.glass)
                    .tint(status == .rejected ? .red : nil)
                    .help(status == .rejected ? "Click or press U to undo" : "X · moved to the Trash when the day is sent to Photos")
                }
                HStack(spacing: 8) {
                    StatusMark(status: status, size: 13)
                    Text(photo.stem).fontWeight(.semibold)
                    Text(detail(status)).foregroundStyle(.secondary).lineLimit(1)
                }
                .font(.callout)
                .frame(maxWidth: .infinity)
                if status != .sent {
                    Button { status == .kept ? session.undoDecision() : session.keep() } label: {
                        Label(status == .kept ? "Kept" : "Keep", systemImage: "checkmark").frame(minWidth: 84)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(status == .kept ? .green : nil)
                    .help(status == .kept ? "Click or press U to undo" : "⏎ · goes to Photos with this recipe when you send the day")
                }
            }
            .controlSize(.large)
            .buttonBorderShape(.capsule)
        }
        .frame(maxWidth: 680)
        .frame(height: 40)
    }

    private func detail(_ status: ReviewStatus) -> String {
        if showJPEG { return "camera JPEG — release Space to see the recipe" }
        let look = session.currentLook
        let ev = session.draft.adjustments.exposure
        var parts = [look.title]
        if ev != 0 { parts.append(EV.label(ev)) }
        if session.draft.adjustments.hasOverrides { parts.append("edited") }
        switch status {
        case .pending: break
        case .kept: parts.append(session.entry(of: photo)?.error.map { "kept · render failed: \($0)" } ?? "kept")
        case .rejected: parts.append("rejected")
        case .sent: parts.append("in Photos")
        }
        if photo.raf == nil { parts.append("JPEG only") }
        return parts.joined(separator: "  ·  ")
    }
}

/// The tiny decision mark used in the caption and the filmstrip.
struct StatusMark: View {
    let status: ReviewStatus
    var size: CGFloat = 12

    var body: some View {
        switch status {
        case .pending: Image(systemName: "circle").font(.system(size: size)).foregroundStyle(.tertiary)
        case .kept: Image(systemName: "checkmark.circle.fill").font(.system(size: size)).foregroundStyle(.green)
        case .rejected: Image(systemName: "xmark.circle.fill").font(.system(size: size)).foregroundStyle(.red)
        case .sent: Image(systemName: "photo.circle.fill").font(.system(size: size)).foregroundStyle(.blue)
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
            Button { session.dismissBanner() } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 12))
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

enum ToastStyle {
    static func color(_ t: Toast.Tint) -> Color {
        switch t {
        case .kept: .green
        case .rejected: .red
        case .undecided: .secondary
        case .sent: .blue
        }
    }
}

/// Send to Photos: confirm, progress, result. Over the photo, like Things' quiet cards.
struct SendCard: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        let s = session.sender
        VStack(spacing: 14) {
            switch s.phase {
            case .idle:
                EmptyView()
            case .confirming(let day, let keep, let reject, let later):
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 40)).foregroundStyle(.blue)
                Text(day == DevelopSession.allPhotos ? "Send all decided photos to Photos?" : "Send \(DayFormat.title(day)) to Photos?")
                    .font(.title3.weight(.semibold))
                VStack(alignment: .leading, spacing: 6) {
                    if keep > 0 { line("checkmark.circle.fill", .green, keep == 1 ? "1 kept photo goes to Photos as RAW+JPEG, with its recipe" : "\(keep) kept photos go to Photos as RAW+JPEG, each with its recipe") }
                    if reject > 0 { line("trash", .red, reject == 1 ? "1 rejected photo moves to the Trash" : "\(reject) rejected photos move to the Trash") }
                    line("folder", .secondary, "The RAF and the final JPEG also stay in Pictures › Cassini")
                    if later > 0 { line("circle", .secondary, later == 1 ? "1 undecided photo stays for later" : "\(later) undecided photos stay for later") }
                }
                .font(.callout)
                HStack {
                    Button("Cancel") { s.cancel() }.buttonStyle(.bordered).keyboardShortcut(.cancelAction)
                    Button("Send to Photos") { s.send(day, session: session) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            case .rendering(let left):
                ProgressView().controlSize(.regular)
                Text("Finishing \(left) render\(left == 1 ? "" : "s") on the camera…").font(.title3.weight(.semibold))
            case .sending(let i, let n):
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 40)).foregroundStyle(.blue)
                Text("Adding \(i) of \(n) to Photos").font(.title3.weight(.semibold))
                ProgressView(value: Double(i - 1), total: Double(max(n, 1))).frame(width: 240)
            case .finished(let text):
                Image(systemName: "checkmark.circle.fill").font(.system(size: 40)).foregroundStyle(.green)
                Text("Sent").font(.title3.weight(.semibold))
                Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Done") { s.cancel() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            case .failed(let text):
                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 40)).foregroundStyle(.orange)
                Text("Couldn't send").font(.title3.weight(.semibold))
                Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Close") { s.cancel() }.buttonStyle(.bordered).keyboardShortcut(.cancelAction)
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .frame(width: 400)
        .padding(.horizontal, 28).padding(.vertical, 26)
        // While it closes there's nothing left to show; keep the shape.
        .frame(minHeight: 200)
        .interactiveDismissDisabled()
    }

    private func line(_ icon: String, _ tint: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 18)
            Text(text).foregroundStyle(.secondary)
        }
    }
}
