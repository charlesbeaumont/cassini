import AppKit
import SwiftUI

@main
struct CassiniApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let session = DevelopSession.shared

    var body: some Scene {
        Window("Cassini", id: "main") {
            RootView()
                .environment(session)
                .frame(minWidth: 1100, minHeight: 720)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import from Camera") { session.startImport() }.keyboardShortcut("i")
                Button("Open Folder…") { FolderPicker.choose(into: session) }.keyboardShortcut("o")
                Button("Rescan Folder") { session.rescan() }.keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run from `swift run` as a plain executable: become a regular foreground app with a Dock icon.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
enum FolderPicker {
    static func choose(into session: DevelopSession) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Develop"
        panel.message = "Choose a folder of RAF + JPG files (or the import root with day folders)."
        if panel.runModal() == .OK, let url = panel.url { session.open(url) }
    }
}
