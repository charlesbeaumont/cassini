import AppKit
import FujiKit
import SwiftUI

struct RootView: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            Group {
                if session.days.isEmpty {
                    WelcomeView()
                } else {
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            DayHeader()
                            PreviewPane()
                            FilmstripView().frame(height: 112)
                        }
                        Divider()
                        InspectorView().frame(width: 330)
                    }
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay { if session.importer.isVisible { ImportCard() } }
            .overlay { if session.sender.isVisible { SendCard() } }
            .toolbar(removing: .title)
            .toolbar(removing: .sidebarToggle)
            .ignoresSafeArea(.container, edges: .top)
        }
        .onAppear {
            KeyMonitor.install(session)
            if SelfTest.isActive { SelfTest.run(session); return }
            if AppConfig.useDemo {
                do { session.open(try DemoLibrary.make()) } catch { session.show(describe(error)) }
            } else {
                session.open(AppConfig.libraryRoot)
            }
            if session.connection == .disconnected { session.connect() }
        }
    }
}

/// The process keys work wherever keyboard focus is (sidebar, buttons, the photo), except while typing in a text field.
/// A window-level monitor, because a focused sidebar list would otherwise swallow the arrows and Return.
@MainActor
enum KeyMonitor {
    private static var installed = false

    static func install(_ session: DevelopSession) {
        guard !installed else { return }
        installed = true
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            let handled = MainActor.assumeIsolated { handle(event, session) }
            return handled ? nil : event
        }
    }

    private static func handle(_ e: NSEvent, _ session: DevelopSession) -> Bool {
        guard session.root != nil, e.window?.attachedSheet == nil, !session.importer.isVisible, !session.sender.isVisible
        else { return false }
        if e.window?.firstResponder is NSTextView { return false }
        if !e.modifierFlags.intersection([.command, .option, .control]).isEmpty { return false }
        if e.keyCode == 49 { // space: hold to compare with the camera JPEG
            if e.type == .keyDown, !e.isARepeat { session.comparing = true } else if e.type == .keyUp { session.comparing = false }
            return true
        }
        guard e.type == .keyDown else { return false }
        switch e.keyCode {
        case 123: session.nudgeExposure(-1)
        case 124: session.nudgeExposure(1)
        case 126: session.step(-1)
        case 125: session.step(1)
        case 36, 76: if !e.isARepeat { session.keep() }
        default:
            guard !e.isARepeat else { return false }
            switch e.charactersIgnoringModifiers?.lowercased() ?? "" {
            case let c where c.count == 1 && "01234567".contains(c): session.pick(slot: Int(c)!)
            case "x": session.reject()
            case "u": session.undoDecision()
            case "r": session.resetAdjustments()
            case "j": session.step(1)
            case "k": session.step(-1)
            default: return false
            }
        }
        return true
    }
}

/// First run, nothing imported yet.
struct WelcomeView: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.aperture")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.tertiary)
            Text("Import your X100VI photos, then process them\none by one with the recipes on your camera.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Import from Camera") { session.startImport() }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 6)
            Text("Photos are copied to Pictures › Cassini, one folder per day.")
                .font(.callout)
                .foregroundStyle(.tertiary)
            if let error = session.banner { Text(error).foregroundStyle(.red).font(.callout) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
