// Development harness: `CASSINI_SELFTEST=<out dir> swift run` opens demo photos (in <out dir>/library) on the
// simulator, types a script of real key presses into the window, saves a PNG of the window after each step, then quits.
// CASSINI_SCRIPT overrides the script: space-separated steps, each a key (2, left, right, up, down, return, a, x, u)
// or "wait" (1 s). Nothing is written to your preferences in this mode.
import AppKit
import Foundation

@MainActor
enum SelfTest {
    static var outDir: URL? {
        ProcessInfo.processInfo.environment["CASSINI_SELFTEST"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
    static var isActive: Bool { outDir != nil }

    static func run(_ session: DevelopSession) {
        guard let out = outDir else { return }
        setvbuf(stdout, nil, _IOLBF, 0)  // line-buffered, so a log file shows progress live
        let script = (ProcessInfo.processInfo.environment["CASSINI_SCRIPT"]
            ?? "wait shot 3 wait shot right right wait shot space-down shot space-up return wait shot x wait shot wait wait wait shot")
            .split(separator: " ").map(String.init)
        switch ProcessInfo.processInfo.environment["CASSINI_APPEARANCE"] {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        Task { @MainActor in
            try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let env = ProcessInfo.processInfo.environment
            if let folder = env["CASSINI_FOLDER"] {
                session.open(URL(fileURLWithPath: folder))
            } else {
                do { session.open(try DemoLibrary.make(at: out.appendingPathComponent("library"))) } catch { print("demo failed: \(error)") }
            }
            let camera = env["CASSINI_ENGINE"] == "camera"
            session.engineOverride = camera ? .camera : .simulator
            session.connect(camera ? .camera : .simulator)
            // Wait for the connection (the camera reads C1–C7 first).
            for _ in 0..<60 where session.connection == .connecting || session.connection == .disconnected {
                try? await Task.sleep(for: .milliseconds(500))
            }
            print("\(stamp()) connection: \(session.connection) looks: \(session.looks.map { "\($0.label) \($0.name)" })")
            try? await Task.sleep(for: .seconds(1))
            var n = 0
            for step in script {
                switch step {
                case "wait": try? await Task.sleep(for: .seconds(1))
                case "send-ask": if let d = session.day { session.sender.ask(d, session: session) }
                case "send-cancel": session.sender.cancel()
                case "more": session.showMore = true
                case "import": print("\(stamp()) import started"); session.startImport()
                case "await-develop":
                    // Until the camera is back in RAW CONV. mode and the import card has closed (5 minutes max).
                    for _ in 0..<600 where session.importer.phase != .idle {
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                    print("\(stamp()) develop: \(session.connection) looks=\(session.looks.count) day=\(session.day ?? "-") photo=\(session.currentID ?? "-")")
                case "await-import":
                    // Until the import is done (or waiting for RAW CONV.), at most 10 minutes.
                    for _ in 0..<1200 {
                        if case .waitingForDevelopMode = session.importer.phase { break }
                        if !session.importer.isBusy { break }
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                    print("\(stamp()) import: \(session.importer.phase)")
                case "await-render":
                    // Until the preview on screen is a finished camera render (60 s max).
                    let t0 = Date()
                    try? await Task.sleep(for: .milliseconds(300))
                    for _ in 0..<600 where session.isRendering { try? await Task.sleep(for: .milliseconds(100)) }
                    print("\(stamp()) render ready in \(String(format: "%.1f", Date().timeIntervalSince(t0)))s look=\(session.currentLook.label) ev=\(session.draft.adjustments.exposure) error=\(session.previewError ?? "-")")
                case "await-queue":
                    let t0 = Date()
                    try? await Task.sleep(for: .milliseconds(300))
                    for _ in 0..<900 where session.fullPending > 0 { try? await Task.sleep(for: .milliseconds(100)) }
                    print("\(stamp()) full renders done in \(String(format: "%.1f", Date().timeIntervalSince(t0)))s")
                case "shot":
                    n += 1
                    snapshot(out.appendingPathComponent(String(format: "%02d.png", n)))
                    print("shot \(n): import=\(session.importer.phase) conn=\(session.connection) photo=\(session.currentID ?? "-") look=\(session.currentLook.label) ev=\(session.draft.adjustments.exposure) "
                          + "rendering=\(session.isRendering) render=\(session.previewIsRender) pending=\(session.day.map { session.tally($0).pending } ?? -1) status=\(session.current.map { session.status(of: $0).rawValue } ?? "-") queue=\(session.fullPending) "
                          + "comparing=\(session.comparing) banner=\(session.banner ?? "-") error=\(session.previewError ?? "-")")
                default:
                    press(step)
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
            NSApp.terminate(nil)
        }
    }

    private static func stamp() -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f.string(from: Date())
    }

    private static func press(_ step: String) {
        guard let window = NSApp.windows.first(where: { $0.isVisible }) else { print("no window"); return }
        let (chars, code, type): (String, UInt16, NSEvent.EventType) = switch step {
        case "left": ("\u{F702}", 123, .keyDown)
        case "right": ("\u{F703}", 124, .keyDown)
        case "down": ("\u{F701}", 125, .keyDown)
        case "up": ("\u{F700}", 126, .keyDown)
        case "return": ("\r", 36, .keyDown)
        case "space-down": (" ", 49, .keyDown)
        case "space-up": (" ", 49, .keyUp)
        default: (step, 0, .keyDown)
        }
        let flags: NSEvent.ModifierFlags = code >= 123 && code <= 126 ? [.function, .numericPad] : []
        guard let ev = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: window.windowNumber, context: nil, characters: chars,
                                        charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { return }
        NSApp.sendEvent(ev)  // the same path as a real key press, so app-level monitors see it
    }

    private static func snapshot(_ url: URL) {
        guard let window = NSApp.windows.first(where: { $0.isVisible }), let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { print("no window to snapshot"); return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
