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
            session.connect()
            // Wait for the connection (the camera reads C1–C7 first).
            for _ in 0..<60 where session.connection == .checking || session.connection == .noCamera {
                try? await Task.sleep(for: .milliseconds(500))
            }
            print("\(stamp()) connection: \(session.connection) looks: \(session.looks.map { $0.title })")
            try? await Task.sleep(for: .seconds(1))
            var n = 0
            for step in script {
                switch step {
                case "wait": try? await Task.sleep(for: .seconds(1))
                case "send-ask": if let d = session.day { session.sender.ask(d, session: session) }
                case "send-cancel": session.sender.cancel()
                case "more", "adjust": session.panelTab = .adjust
                case "looks": session.panelTab = .recipes
                case "state-none": session.pretend(.noCamera)
                case "state-card": session.pretend(.cardReader)
                case "state-hung": session.pretend(.notResponding)
                case "override":
                    var d = session.draft
                    d.adjustments.grain = .off
                    d.adjustments.shadow = 2
                    d.adjustments.clarity = 3
                    session.draft = d
                case "slot-4": session.slots.ask(4)
                case "slot-5": session.slots.ask(5)
                case "slot-photo": session.recipeEditor.update(slot: 3, from: session.currentLook, session.draft.adjustments)
                case "slot-confirm": session.slots.confirm(session: session)
                case "slot-undo": session.slots.undo(session: session)
                case "recipes": session.recipeEditor.show()
                case "photos": session.recipeEditor.isShown = false
                case "recipe-new": session.recipeEditor.new()
                case "recipe-c3": session.recipeEditor.selection = "C3"
                case "recipe-shuffle": session.recipePreview.shuffle()
                case "recipe-c5": session.recipeEditor.selection = "C5"
                case "recipe-edit":
                    session.recipeEditor.content?.recipe.shadow = 2
                    session.recipeEditor.content?.whiteBalance = .mode(.kelvin)
                    session.recipeEditor.content?.extras.smoothSkin = .weak
                case "recipe-white": session.recipeEditor.content?.whiteBalance = .whitePriority
                case "adjust-white": session.draft.adjustments.whiteBalance = .whitePriority
                case "adjust-auto": session.draft.adjustments.whiteBalance = .mode(.auto)
                case "recipe-mono":
                    session.recipeEditor.content?.name = "Harbour Morning"
                    session.recipeEditor.content?.recipe.filmSim = .acrosR
                    session.recipeEditor.content?.extras.dRangePriority = 1
                case "recipe-save": session.recipeEditor.save()
                case "recipe-from": session.recipeEditor.from(session.currentLook, session.draft.adjustments)
                case "small": NSApp.windows.first { $0.isVisible }?.setContentSize(NSSize(width: 1100, height: 720))
                case "large": NSApp.windows.first { $0.isVisible }?.setContentSize(NSSize(width: 1512, height: 900))
                case "show-all": session.toggleFilter(.all)
                case "show-undecided": session.toggleFilter(.undecided)
                case "show-kept": session.toggleFilter(.kept)
                case "show-rejected": session.toggleFilter(.rejected)
                case "all": session.day = DevelopSession.allPhotos
                case "import-ask": session.startImport()
                case "import-confirm": session.importer.confirm(session: session)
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
                    print("\(stamp()) render ready in \(String(format: "%.1f", Date().timeIntervalSince(t0)))s look=\(session.currentLook.id) ev=\(session.draft.adjustments.exposure) error=\(session.previewError ?? "-")")
                case "await-queue":
                    let t0 = Date()
                    try? await Task.sleep(for: .milliseconds(300))
                    for _ in 0..<900 where session.fullPending > 0 { try? await Task.sleep(for: .milliseconds(100)) }
                    print("\(stamp()) full renders done in \(String(format: "%.1f", Date().timeIntervalSince(t0)))s")
                case "shot":
                    n += 1
                    snapshot(out.appendingPathComponent(String(format: "%02d.png", n)))
                    print("shot \(n): import=\(session.importer.phase) conn=\(session.connection) photo=\(session.currentID ?? "-") look=\(session.currentLook.id) ev=\(session.draft.adjustments.exposure) "
                          + "rendering=\(session.isRendering) render=\(session.previewIsRender) pending=\(session.day.map { session.tally($0).pending } ?? -1) status=\(session.current.map { session.status(of: $0).rawValue } ?? "-") queue=\(session.fullPending) "
                          + "before=\(session.showsBefore) banner=\(session.banner ?? "-") error=\(session.previewError ?? "-")")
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

    /// The window as it is on screen, glass included. Drawing the view into a bitmap leaves glass out, and an app may
    /// always capture its own window.
    private static func snapshot(_ url: URL) {
        guard let main = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent == nil }) else { print("no window to snapshot"); return }
        if let sheet = main.attachedSheet { capture(sheet, url.deletingPathExtension().appendingPathExtension("sheet.png")) }
        capture(main, url)
    }

    private static func capture(_ window: NSWindow, _ url: URL) {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
           let cg = unsafeBitCast(f, to: Capture.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?.takeRetainedValue() {
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: url)
            return
        }
        print("window capture unavailable; drawing the view instead (no glass)")
        guard let view = window.contentView?.superview ?? window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
