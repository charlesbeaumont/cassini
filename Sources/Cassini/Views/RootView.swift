import AppKit
import FujiKit
import SwiftUI

struct RootView: View {
    @Environment(DevelopSession.self) private var session
    @AppStorage("showSettingsPanel") private var showPanel = true
    @AppStorage("showRecipePreview") private var showPreview = true

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            Group {
                if session.recipeEditor.isShown {
                    RecipesPage()
                } else if session.days.isEmpty {
                    WelcomeView()
                } else {
                    VStack(spacing: 0) {
                        PreviewPane()
                        FilmstripView().frame(height: 108)
                        FilterBar()
                    }
                }
            }
            .navigationTitle(session.recipeEditor.isShown ? "Recipes" : DayTitle.title(session))
            .navigationSubtitle(session.recipeEditor.isShown ? "" : DayTitle.progress(session))
            .toolbar {
                if session.recipeEditor.isShown {
                    ToolbarItem(placement: .primaryAction) {
                        Button { session.recipeEditor.new() } label: { Label("New Recipe", systemImage: "plus") }.help("New recipe · ⌘N")
                    }
                    if !session.days.isEmpty {
                        ToolbarSpacer(.fixed, placement: .primaryAction)
                        ToolbarItem(placement: .primaryAction) {
                            Button { showPreview.toggle() } label: { Label("Preview", systemImage: "sidebar.trailing") }
                                .help(showPreview ? "Hide the preview" : "Show the recipe on some of your photos")
                        }
                    }
                } else if !session.days.isEmpty {
                    ToolbarItem(placement: .primaryAction) { SendButton() }
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                    ToolbarItem(placement: .primaryAction) {
                        Button { showPanel.toggle() } label: { Label("Settings Panel", systemImage: "sidebar.trailing") }
                            .help(showPanel ? "Hide the settings panel" : "Show the settings panel")
                    }
                }
            }
            .inspector(isPresented: Binding(get: { showPanel && !session.days.isEmpty && !session.recipeEditor.isShown },
                                              set: { if !session.recipeEditor.isShown { showPanel = $0 } })) {
                InspectorView().inspectorColumnWidth(min: 290, ideal: 320, max: 380)
            }
        }
        .sheet(isPresented: Binding(get: { session.importer.isVisible }, set: { if !$0 { session.importer.dismiss() } })) { ImportCard() }
        .sheet(isPresented: Binding(get: { session.sender.isVisible }, set: { if !$0 { session.sender.cancel() } })) { SendCard() }
        .onAppear {
            KeyMonitor.install(session)
            if SelfTest.isActive { SelfTest.run(session); return }
            if AppConfig.useDemo {
                do { session.open(try DemoLibrary.make()) } catch { session.show(describe(error)) }
            } else {
                session.open(AppConfig.libraryRoot)
            }
            session.connect()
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
        guard session.root != nil, e.window?.attachedSheet == nil, e.window?.sheetParent == nil, !session.importer.isVisible, !session.sender.isVisible,
              !session.recipeEditor.isShown  // no photo to see, so none to decide on
        else { return false }
        if e.window?.firstResponder is NSTextView { return false }
        if !e.modifierFlags.intersection([.command, .option, .control]).isEmpty { return false }
        if e.keyCode == 49 { // space: before and after
            if !(e.type == .keyDown && e.isARepeat) { session.compareKey(down: e.type == .keyDown, at: e.timestamp) }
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
            case "u": session.undo()
            case "r": session.resetAdjustments()
            case "c": session.copySettings()
            case "v": session.pasteSettings()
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
