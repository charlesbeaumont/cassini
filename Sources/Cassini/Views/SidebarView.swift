import SwiftUI

/// Things-style sidebar: smart lists with coloured icons and counts, the day folders below, camera status in the footer.
struct SidebarView: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        List(selection: Binding<PhotoFilter?>(get: { session.filter }, set: { session.filter = $0 ?? .all })) {
            Section {
                Button { session.startImport() } label: {
                    Label { Text("Import from Camera") } icon: { Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue) }
                }
                .buttonStyle(.plain)
                .disabled(session.importer.isBusy)
                .help("Copy new photos off the camera (CONNECTION MODE › USB CARD READER) · ⌘I")
            }
            Section {
                row(.status(.pending), "To Do", "tray.fill", .blue)
                row(.status(.approved), "Approved", "checkmark.circle.fill", .green)
                row(.status(.keptJPEG), "Kept JPEG", "photo.fill", .teal)
                row(.status(.rejected), "Rejected", "xmark.circle.fill", .secondary)
            }
            Section {
                row(.all, "All Photos", "square.stack.fill", .orange)
            }
            if session.days.count > 0 {
                Section(session.root?.lastPathComponent ?? "Days") {
                    ForEach(session.days, id: \.self) { d in
                        row(.day(d), DayFormat.title(d), "calendar", .red)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
    }

    private func row(_ f: PhotoFilter, _ title: String, _ icon: String, _ tint: Color) -> some View {
        let n = session.count(f)
        return Label {
            Text(title)
        } icon: {
            Image(systemName: icon).foregroundStyle(tint)
        }
        .badge(n > 0 ? Text("\(n)") : nil)
        .tag(f)
    }
}

/// Camera connection + the few app-level actions, like the bottom bar of Things' sidebar.
struct SidebarFooter: View {
    @Environment(DevelopSession.self) private var session
    @AppStorage("engine") private var engineChoice = EngineChoice.simulator.rawValue

    var body: some View {
        HStack(spacing: 8) {
            status
            Spacer(minLength: 4)
            Menu {
                Picker("Render with", selection: Binding(get: { engineChoice }, set: { new in
                    engineChoice = new
                    session.connect(EngineChoice(rawValue: new) ?? .simulator)
                })) {
                    ForEach(EngineChoice.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
                Button("Reconnect") { session.connect(EngineChoice(rawValue: engineChoice) ?? .simulator) }
                Divider()
                Button("Import from Camera") { session.startImport() }
                Button("Open Folder…") { FolderPicker.choose(into: session) }
                Button("Show Developed Photos") { session.revealDeveloped() }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var status: some View {
        switch session.connection {
        case .disconnected:
            dot(.secondary, "Not connected")
        case .connecting:
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Connecting…").foregroundStyle(.secondary) }
        case .connected(let kind) where kind == "simulated":
            dot(.orange, "Simulator").help("No camera. Looks are rough stand-ins, not Fuji colour.")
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
    /// "2026-12-01" → "Tue 1 Dec"; anything else as is.
    static func title(_ folder: String) -> String {
        parse.date(from: folder).map(show.string(from:)) ?? folder
    }
}
