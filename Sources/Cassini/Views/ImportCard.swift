import SwiftUI

/// The import, shown over the photo like Things' quiet cards: what's happening, one line of help, one action.
struct ImportCard: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        let imp = session.importer
        VStack(spacing: 14) {
            switch imp.phase {
            case .idle:
                EmptyView()
            case .choosing:
                ImportChoice()
            case .waitingForCard:
                header("arrow.down.circle", .blue, "Switch the camera to card reader")
                hint("CONNECTION MODE › USB CARD READER.\nThe import starts by itself.")
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(waiting).foregroundStyle(.secondary).font(.callout)
                }
                Button("Cancel") { imp.dismiss() }.buttonStyle(.bordered).keyboardShortcut(.cancelAction)
            case .connecting:
                header("arrow.down.circle", .blue, "Looking for the camera…")
                hint("Camera on, CONNECTION MODE › USB CARD READER, USB-C data cable.")
                ProgressView().controlSize(.small)
            case .listing:
                header("arrow.down.circle", .blue, "Reading the card…")
                ProgressView().controlSize(.small)
            case .downloading(let p):
                header("arrow.down.circle", .blue, "Importing photo \(p.photo) of \(p.photos)")
                ProgressView(value: p.fraction)
                    .frame(width: 260)
                hint([p.name, p.timeLeft()].compactMap { $0 }.joined(separator: " · "))
                    .monospacedDigit()
            case .waitingForDevelopMode(let r):
                header("checkmark.circle.fill", .green, r.title)
                if !r.detail.isEmpty { hint(r.detail) }
                hint("Now switch the camera to\nCONNECTION MODE › USB RAW CONV./BACKUP RESTORE.\nCassini continues by itself.")
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(waiting).foregroundStyle(.secondary).font(.callout)
                }
                HStack {
                    if r.older > 0 { Button("Import Older Too") { imp.importOlder(session: session) }.buttonStyle(.bordered) }
                    Button("Not Now") { imp.dismiss() }.buttonStyle(.bordered)
                }
            case .finished(let r):
                header(r.isComplete ? "checkmark.circle.fill" : "exclamationmark.circle.fill", r.isComplete ? .green : .orange, r.title)
                if !r.detail.isEmpty { hint(r.detail) }
                HStack {
                    if !r.isComplete {
                        Button("Close") { imp.dismiss() }.buttonStyle(.bordered)
                        Button("Continue Import") { imp.resume(session: session) }.buttonStyle(.borderedProminent)
                    } else {
                        if r.older > 0 { Button("Import Older Too") { imp.importOlder(session: session) }.buttonStyle(.bordered) }
                        Button("OK") { imp.dismiss() }.buttonStyle(.borderedProminent)
                    }
                }
            case .failed(let text):
                header("exclamationmark.circle.fill", .orange, "Couldn't import")
                hint(text)
                HStack {
                    Button("Try Again") { session.startImport() }.buttonStyle(.borderedProminent)
                    Button("Close") { imp.dismiss() }.buttonStyle(.bordered)
                }
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .frame(width: 420)
        .padding(.horizontal, 28).padding(.vertical, 26)
        // While it closes there's nothing left to show; keep the shape.
        .frame(minHeight: 200)
        .interactiveDismissDisabled()
    }

    /// What the camera is doing while the card waits for it to change mode.
    private var waiting: String {
        switch session.connection {
        case .noCamera: "No camera on USB right now"
        case .checking: "Checking the camera…"
        case .connected: "The camera is in USB RAW CONV."
        case .cardReader: "The camera is in USB CARD READER"
        case .otherMode(let mode): "The camera is in \(mode)"
        case .notResponding: "The camera isn't responding: switch it off and on"
        case .importing, .failed: "Waiting for the camera…"
        }
    }

    private func header(_ icon: String, _ tint: Color, _ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(tint)
            Text(text).font(.title3.weight(.semibold))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
    }
}

/// Step 1 of an import: which photos. Defaults to everything taken since the newest photo already imported.
struct ImportChoice: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        @Bindable var imp = session.importer
        let idx = imp.index
        VStack(spacing: 14) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 40)).foregroundStyle(.blue)
            Text("Import from Camera").font(.title3.weight(.semibold))
            if let last = imp.lastImportAt {
                Text("Last import \(last.formatted(date: .abbreviated, time: .shortened))")
                    .font(.callout).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 10) {
                Picker("Import", selection: $imp.scope) {
                    if let from = idx.completeThrough {
                        Text("New since the last import (taken after \(from.date.formatted(date: .abbreviated, time: .shortened)))")
                            .tag(ImportController.Scope.sinceLast)
                    }
                    Text("Taken after…").tag(ImportController.Scope.since)
                    Text("Everything on the card that isn't imported yet").tag(ImportController.Scope.everything)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                if imp.scope == .since {
                    DatePicker("Taken after", selection: $imp.customDate, displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.field)
                        .labelsHidden()
                        .padding(.leading, 22)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Label("Photos already in Pictures › Cassini are never copied again or overwritten, so your edits are safe.",
                  systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Camera: CONNECTION MODE › USB CARD READER")
                .font(.caption).foregroundStyle(.tertiary)
            HStack {
                Button("Cancel") { imp.dismiss() }.buttonStyle(.bordered).keyboardShortcut(.cancelAction)
                Button("Import") { imp.confirm(session: session) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
    }
}
