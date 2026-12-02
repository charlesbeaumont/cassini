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
                Button("Show Library in Finder") { session.revealLibrary() }.keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Reload Library") { session.rescan() }.keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                Button("Send Day to Photos…") { if let d = session.day { session.sender.ask(d, session: session) } }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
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
