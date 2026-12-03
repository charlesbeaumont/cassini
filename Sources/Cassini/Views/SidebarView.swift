import SwiftUI

/// Things-style sidebar: import at the top, then one row per import day. A day shows how many photos are left to
/// decide, or a check once it has been sent to Photos.
struct SidebarView: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        List(selection: Binding<String?>(get: { session.day }, set: { if let d = $0 { session.day = d } })) {
            Section {
                Button { session.startImport() } label: {
                    Label { Text("Import from Camera") } icon: { Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue) }
                }
                .buttonStyle(.plain)
                .disabled(session.importer.isBusy)
                .help("Copy new photos off the camera (CONNECTION MODE › USB CARD READER) into Pictures › Cassini · ⌘I")
            }
            Section {
                AllPhotosRow().tag(DevelopSession.allPhotos)
            }
            Section("Days") {
                ForEach(session.days, id: \.self) { d in
                    DayRow(day: d).tag(d)
                }
                if session.days.isEmpty {
                    Text("Nothing imported yet").foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
    }
}

struct AllPhotosRow: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        let left = session.undecided(on: DevelopSession.allPhotos)
        Label {
            Text("All Photos")
        } icon: {
            Image(systemName: "square.stack.fill").foregroundStyle(.orange)
        }
        .badge(left > 0 ? Text("\(left)") : nil)
        .help("Every photo from every day. Send to Photos here sends everything that's decided.")
    }
}

struct DayRow: View {
    @Environment(DevelopSession.self) private var session
    let day: String

    var body: some View {
        let left = session.undecided(on: day)
        let sent = session.isSent(day)
        Label {
            Text(DayFormat.title(day))
        } icon: {
            Image(systemName: sent ? "checkmark.circle.fill" : "calendar").foregroundStyle(sent ? .green : .red)
        }
        .badge(left > 0 ? Text("\(left)") : nil)
        .help(sent ? "Sent to Photos" : left > 0 ? "\(left) photo\(left == 1 ? "" : "s") to decide" : "Decided · ready to send to Photos")
    }
}

/// Camera status and the library's location, like the bottom bar of Things' sidebar.
struct SidebarFooter: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { session.revealLibrary() } label: {
                Label("Pictures › Cassini", systemImage: "folder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Imported photos live in \((session.root ?? AppConfig.libraryRoot).path). Click to show in Finder.")
            HStack(spacing: 8) {
                status
                Spacer(minLength: 4)
                Button { session.connect() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Reconnect the camera and re-read C1–C7")
            }
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var status: some View {
        switch session.connection {
        case .disconnected:
            dot(.secondary, "Camera not connected")
        case .connecting:
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Connecting…").foregroundStyle(.secondary) }
        case .connected(let kind) where kind == "simulated":
            dot(.orange, "Simulator")
        case .connected:
            dot(.green, "X100VI")
        case .failed(let why):
            dot(.red, "Camera not ready").help(why)
        }
    }

    private func dot(_ c: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(c).frame(width: 7, height: 7)
            Text(text).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

enum DayFormat {
    private static let parse: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f }()
    private static let show: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE d MMM"; return f }()
    private static let long: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEEE d MMMM"; return f }()
    /// "2026-12-01" → "Tue 1 Dec"; anything else as is.
    static func title(_ folder: String) -> String { parse.date(from: folder).map(show.string(from:)) ?? folder }
    /// "2026-12-01" → "Tuesday 1 December".
    static func longTitle(_ folder: String) -> String { parse.date(from: folder).map(long.string(from:)) ?? folder }
    static func isDay(_ s: String) -> Bool { parse.date(from: s) != nil }
    private static let tiny: DateFormatter = { let f = DateFormatter(); f.dateFormat = "d MMM"; return f }()
    /// "2026-12-01" → "1 Dec".
    static func short(_ folder: String) -> String { parse.date(from: folder).map(tiny.string(from:)) ?? folder }
}
