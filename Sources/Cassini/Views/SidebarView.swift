import SwiftUI

/// Things-style sidebar: import at the top, then one row per import day. A day shows how many photos are left to
/// decide, or a check once it has been sent to Photos.
struct SidebarView: View {
    @Environment(DevelopSession.self) private var session
    private static let recipes = "*recipes*"

    var body: some View {
        List(selection: Binding<String?>(get: { session.recipeEditor.isShown ? Self.recipes : session.day }, set: { row in
            guard let row else { return }
            if row == Self.recipes { session.recipeEditor.show(); return }
            session.recipeEditor.isShown = false
            session.day = row
        })) {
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
                Label { Text("Recipes") } icon: { Image(systemName: "camera.filters").foregroundStyle(.purple) }
                    .tag(Self.recipes)
                    .help("See and change C1–C7 on the camera and your own recipes")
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
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                status
                Spacer(minLength: 4)
                Button { session.connect() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .disabled(session.importer.isBusy || session.connection == .checking)
                    .help("Check the camera now and re-read C1–C7. Cassini also notices changes by itself.")
            }
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var status: some View {
        switch session.connection {
        case .noCamera:
            row(.secondary, "No camera", "Connect it by USB and switch it on")
        case .checking:
            row(nil, "Checking the camera…")
        case .connected(let kind) where kind == "simulated":
            row(.orange, "Simulator")
        case .connected:
            row(.green, "X100VI", session.fullPending > 0 ? "Rendering \(session.fullPending)…" : "RAW conversion")
        case .cardReader:
            row(.blue, "X100VI", "Card reader · switch to USB RAW CONV. to edit")
        case .otherMode(let mode):
            row(.orange, "X100VI", "\(mode) · switch to USB RAW CONV. to edit")
        case .importing:
            row(nil, "X100VI", "Importing")
        case .notResponding:
            row(.red, "Camera not responding", "Switch it off, wait 3 seconds, switch it on")
        case .failed(let why):
            row(.orange, "Camera not ready", "Trying again…").help(why)
        }
    }

    /// A dot (or a spinner while busy), what it is, and one line on what it's doing or what to do.
    private func row(_ c: Color?, _ title: String, _ detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Group {
                if let c { Circle().fill(c).frame(width: 7, height: 7) } else { ProgressView().controlSize(.mini) }
            }
            .frame(width: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let detail {
                    // No fixedSize here: outside a scroll view it makes the whole window as tall as this text in a sliver.
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
        }
        .accessibilityElement(children: .combine)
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
