import AppKit
import SwiftUI

@main
struct CassiniApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let session = DevelopSession.shared
    /// "dark" (default), "light" or "system". View › Appearance.
    @AppStorage("appearance") private var appearance = Appearance.dark.rawValue

    var body: some Scene {
        Window("Cassini", id: "main") {
            RootView()
                .environment(session)
                .frame(minWidth: 1100, minHeight: 720)
                .onAppear { Appearance.apply(appearance) }
                .onChange(of: appearance) { _, new in Appearance.apply(new) }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import from Camera…") { session.startImport() }.keyboardShortcut("i")
                Button("New Recipe…") { session.recipeEditor.new() }.keyboardShortcut("n")
                Button("Show Library in Finder") { session.revealLibrary() }.keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Reload Library") { session.rescan() }.keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                Button("Send Day to Photos…") { if let d = session.day { session.sender.ask(d, session: session) } }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(session.recipeEditor.isShown)
            }
            InspectorCommands()
            CommandGroup(after: .sidebar) {
                ForEach(Array(PhotoFilter.choices.enumerated()), id: \.offset) { i, c in
                    Toggle("Show \(c.title)", isOn: Binding(get: { session.filter.isOn(c.filter) }, set: { _ in session.toggleFilter(c.filter) }))
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
                .disabled(session.recipeEditor.isShown || session.days.isEmpty)
                Divider()
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
                Divider()
            }
        }
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case dark, light, system
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dark: "Dark"
        case .light: "Light"
        case .system: "Match System"
        }
    }

    @MainActor
    static func apply(_ raw: String) {
        // The self-test can force one (CASSINI_APPEARANCE=light|dark) without touching your setting.
        let chosen = ProcessInfo.processInfo.environment["CASSINI_APPEARANCE"] ?? raw
        switch Appearance(rawValue: chosen) ?? .dark {
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .system: NSApp.appearance = nil
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run from `swift run` as a plain executable: become a regular foreground app with a Dock icon.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    /// Quitting while photos are being added, or a slot on the camera is being written, waits for that to finish.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let session = DevelopSession.shared
        if session.recipeEditor.hasUnsaved, !SelfTest.isActive {
            let alert = NSAlert()
            alert.messageText = "Quit without saving your recipe changes?"
            alert.informativeText = "Some recipes are marked New or Edited on the Recipes page. Their changes are lost when you quit."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
            if alert.runModal() == .alertFirstButtonReturn {
                session.recipeEditor.show()
                return .terminateCancel
            }
        }
        guard session.sender.isBusy || session.slots.isBusy else { return .terminateNow }
        Task { @MainActor in
            while session.sender.isBusy || session.slots.isBusy { try? await Task.sleep(for: .milliseconds(200)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
