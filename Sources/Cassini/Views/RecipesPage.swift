import FujiKit
import SwiftUI

/// The sidebar's Recipes: C1–C7 and your own on the left, every setting of the chosen one next to it, and on the right
/// what it does to some of your photos.
struct RecipesPage: View {
    @Environment(DevelopSession.self) private var session
    @AppStorage("showRecipePreview") private var showPreview = true

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                page
                if showPreview, !session.days.isEmpty {
                    Divider()
                    RecipePreviewPanel().frame(width: RecipePreviewPanel.width(in: g.size))
                }
            }
        }
    }

    private var page: some View {
        HStack(spacing: 0) {
            RecipeList().frame(width: 230)
            Divider()
            VStack(spacing: 0) {
                if session.recipeEditor.content != nil {
                    RecipeForm()
                    Divider()
                    RecipeButtons()
                } else {
                    ContentUnavailableView {
                        Label(session.recipeEditor.slot == nil ? "No Recipe Selected" : "Can't Be Edited Here", systemImage: "camera.filters")
                    } description: {
                        Text(session.recipeEditor.slot.map { "C\($0) uses a setting Cassini can't read, such as DR Auto. Change it on the camera." }
                             ?? "Choose a recipe, or make a new one with +.")
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct RecipeList: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        @Bindable var editor = session.recipeEditor
        List(selection: $editor.selection) {
            Section("On the Camera") {
                ForEach(editor.onCamera) { row($0) }
                if editor.onCamera.isEmpty {
                    Text("Connect the camera in USB RAW CONV. mode to see C1–C7.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("My Recipes") {
                ForEach(editor.mine) { row($0) }
                if editor.mine.isEmpty {
                    Text("Make one with +, or copy one from the camera.").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.inset)
        .safeAreaInset(edge: .bottom, spacing: 0) { RecipeSites() }
    }

    private func row(_ look: Look) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(look.name.isEmpty ? "No name" : look.name).lineLimit(1)
                Text(look.recipe?.filmSim.rawValue ?? "Uses a setting Cassini can't read").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if session.recipeEditor.isChanged(look.id) { Text(session.recipeEditor.isNew(look.id) ? "New" : "Edited").font(.caption).foregroundStyle(.orange) }
            if let n = look.slot { Text("C\(n)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 3)
        .tag(look.id)
        .accessibilityElement(children: .combine)
    }
}

/// Where to find recipes. Opens in your browser.
private struct RecipeSites: View {
    private let sites = [
        ("Fuji Recipes", "https://fujirecipes.co/recipes"),
        ("Filmsim Recipes", "https://filmsimrecipes.com/cameras/x100vi/"),
        ("FUJISTYLE", "https://www.fujistyleapp.com/fujifilm-recipes/?camera=X100VI&scene=hot"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Find recipes").foregroundStyle(.tertiary)
            ForEach(sites, id: \.0) { name, url in
                Link(destination: URL(string: url)!) {
                    HStack(spacing: 4) {
                        Text(name)
                        Image(systemName: "arrow.up.right").imageScale(.small).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .pointerStyle(.link)
                .help(url)
            }
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background)
    }
}

/// Every setting as a menu, in the order and groups recipe sites use, so copying one over is a matter of going down the
/// page: film simulation and dynamic range, effects, white balance with its shift, then the six numbers.
private struct RecipeForm: View {
    @Environment(DevelopSession.self) private var session

    private var editor: RecipeEditor { session.recipeEditor }
    private var c: CameraRecipe { editor.content ?? CameraRecipe(recipe: Recipe(name: "", filmSim: .provia)) }

    var body: some View {
        let mono = c.recipe.filmSim.isMonochrome, priority = c.extras.dRangePriority != 0
        Form {
            Section {
                TextField("Name", text: bind(\.recipe.name))
            } footer: {
                if let note { footnote(note) }
            }
            Section {
                choice("Film Simulation", \.recipe.filmSim, FilmSimulation.allCases) { $0.rawValue }
                choice("Dynamic Range", \.recipe.dynamicRange, DynamicRange.allCases) { $0.rawValue }.disabled(priority)
            }
            Section {
                choice("Grain Effect", \.recipe.grain, Grain.allCases) { $0.rawValue.replacingOccurrences(of: " ", with: " / ") }
                if !mono {
                    choice("Color Chrome Effect", \.recipe.colorChrome, Effect.allCases) { $0.rawValue }
                    choice("Color Chrome FX Blue", \.recipe.colorChromeFxBlue, Effect.allCases) { $0.rawValue }
                }
                LabeledContent("White Balance") {
                    HStack(spacing: 12) {
                        choice("White Balance", \.whiteBalance, WhiteBalanceSetting.forRecipes) { $0.name }
                        if c.whiteBalance == .mode(.kelvin) {
                            choice("Color Temperature", \.recipe.kelvin, Array(stride(from: 2500, through: 10000, by: 100))) { "\($0)K" }
                        }
                    }
                    .labelsHidden().fixedSize()
                }
                LabeledContent("WB Shift") {
                    HStack(spacing: 6) {
                        Text("Red").foregroundStyle(.red)
                        choice("WB Shift Red", \.recipe.wbShiftR, down(9), signed)
                        Text("Blue").foregroundStyle(.blue).padding(.leading, 10)
                        choice("WB Shift Blue", \.recipe.wbShiftB, down(9), signed)
                    }
                    .labelsHidden().fixedSize()
                }
                if editor.slot == nil { shooting }
            }
            Section {
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        tile("Highlight", \.recipe.highlight, halves, signed).disabled(priority)
                        tile("Shadow", \.recipe.shadow, halves, signed).disabled(priority)
                        if mono { Color.clear.gridCellUnsizedAxes(.vertical) } else { tile("Color", \.recipe.color, down(4), signed) }
                    }
                    GridRow {
                        tile("Sharpness", \.recipe.sharpness, down(4), signed)
                        tile("Noise Reduction", \.recipe.noiseReduction, down(4), signed)
                        tile("Clarity", \.recipe.clarity, down(5), signed)
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text("Adjustments")
            } footer: {
                if priority { footnote("While D Range Priority is on, the camera sets dynamic range, highlight and shadow itself.") }
            }
            Section("Rarely in a Recipe") {
                choice("Smooth Skin Effect", \.extras.smoothSkin, Effect.allCases) { $0.rawValue }
                choice("D Range Priority", \.extras.dRangePriority, [0, 1, 2]) { ["Off", "Weak", "Strong"][$0] }
                if mono {
                    choice("Tint Warm / Cool", \.extras.monoWarmCool, down(18), signed)
                    choice("Tint Magenta / Green", \.extras.monoMagentaGreen, down(18), signed)
                }
            }
        }
        .formStyle(.grouped)
        // A menu or the name field must not carry over to the next recipe.
        .id(editor.selection)
    }

    /// Sites give these with a recipe. The camera doesn't keep them in a slot, so they're only for your own.
    @ViewBuilder private var shooting: some View {
        let evs = (-9...9).reversed().map { $0 }
        LabeledContent("Exposure Comp.") {
            HStack(spacing: 6) {
                picker("Exposure from", c.exposureFrom, evs, ev, none: "Not set") { v in change { $0.setExposure(from: v) } }
                if c.exposureFrom != nil {
                    Text("to").foregroundStyle(.secondary)
                    picker("Exposure to", c.exposureTo, evs, ev, none: "Not set") { v in change { $0.setExposure(to: v) } }
                }
            }
            .labelsHidden().fixedSize()
        }
        .help("A reminder shown with the photo. Set the exposure itself per photo.")
        picker("ISO", c.isoMax, [400, 800, 1600, 3200, 6400, 12800], { "Auto, up to \($0)" }, none: "Not set") { v in change { $0.isoMax = v } }
            .help("A reminder. The camera doesn't keep it in C1–C7.")
    }

    private var note: String? {
        if let out = editor.selection.flatMap({ editor.leftOut[$0] }) { return "Stays with the photo: \(out.joined(separator: ", "))." }
        guard editor.isChanged, editor.slot != nil, c.name != c.recipe.cameraName, session.cameraSlots.first(where: { $0.id == editor.selection })?.name != c.name else { return nil }
        return "The camera shows at most 14 plain characters: “\(c.recipe.cameraName)”."
    }

    private func footnote(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Menus

    private var halves: [Double] { (-4...8).reversed().map { Double($0) / 2 } }
    private func down(_ n: Int) -> [Int] { (-n...n).reversed() }

    private func change(_ body: (inout CameraRecipe) -> Void) { var x = c; body(&x); editor.content = x }

    private func bind<T>(_ kp: WritableKeyPath<CameraRecipe, T>) -> Binding<T> {
        Binding(get: { c[keyPath: kp] }, set: { v in change { $0[keyPath: kp] = v } })
    }

    private func choice<T: Hashable>(_ title: String, _ kp: WritableKeyPath<CameraRecipe, T>, _ options: [T], _ name: @escaping (T) -> String) -> some View {
        Picker(title, selection: bind(kp)) { items(c[keyPath: kp], options, name) }.pickerStyle(.menu)
    }

    private func picker<T: Hashable>(_ title: String, _ now: T?, _ options: [T], _ name: @escaping (T) -> String, none: String, _ set: @escaping (T?) -> Void) -> some View {
        Picker(title, selection: Binding(get: { now }, set: { set($0) })) {
            Text(none).tag(T?.none)
            Divider()
            ForEach(options, id: \.self) { Text(name($0)).tag(T?.some($0)) }
        }
        .pickerStyle(.menu)
    }

    /// A value set on the camera that isn't in the list, such as 5250K, is shown too.
    @ViewBuilder private func items<T: Hashable>(_ now: T, _ options: [T], _ name: @escaping (T) -> String) -> some View {
        if !options.contains(now) { Text(name(now)).tag(now) }
        ForEach(options, id: \.self) { Text(name($0)).tag($0) }
    }

    /// A number the way recipe cards show it: large, with its name below. The whole tile opens the menu.
    private func tile<T: Hashable>(_ title: String, _ kp: WritableKeyPath<CameraRecipe, T>, _ options: [T], _ name: @escaping (T) -> String) -> some View {
        Tile(title: title, value: name(c[keyPath: kp])) {
            Picker(title, selection: bind(kp)) { items(c[keyPath: kp], options, name) }.pickerStyle(.inline).labelsHidden()
        }
    }

    private func ev(_ t: Int) -> String { t == 0 ? "0" : EV.label(Double(t) / 3).replacingOccurrences(of: " EV", with: "") }
    private func signed(_ v: Int) -> String { v > 0 ? "+\(v)" : v < 0 ? "−\(-v)" : "0" }
    private func signed(_ v: Double) -> String {
        let s = v == v.rounded() ? String(Int(abs(v))) : String(format: "%.1f", abs(v))
        return v > 0 ? "+" + s : v < 0 ? "−" + s : "0"
    }
}

private struct Tile<Items: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let value: String
    @ViewBuilder let items: Items

    var body: some View {
        Menu { items } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top) {
                    Text(value).font(.title2.weight(.semibold).monospacedDigit())
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                }
                Text(title).font(.callout).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// The bottom of the page: save, or upload. Uploading asks in a small window and reports right here.
private struct RecipeButtons: View {
    @Environment(DevelopSession.self) private var session
    @AppStorage("showRecipePreview") private var showPreview = true

    var body: some View {
        HStack(spacing: 10) {
            switch session.slots.phase {
            case .uploading(let slot):
                ProgressView().controlSize(.small)
                Text("Uploading to C\(slot)…").foregroundStyle(.secondary)
                Spacer()
            default: buttons
            }
        }
        .frame(minHeight: 28)
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        .padding(.horizontal, 20).padding(.vertical, 14)
        // Only the buttons answer: the setter would take the question back before Upload is handled.
        .alert(asking.map(question) ?? "", isPresented: Binding(get: { asking != nil }, set: { _ in }), presenting: asking) { _ in
            Button("Upload") { session.slots.confirm(session: session) }.keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) { session.slots.dismiss() }
        } message: { _ in Text("This changes the recipe on your camera.") }
    }

    private var asking: Int? { if case .confirming(let slot) = session.slots.phase { slot } else { nil } }

    private func question(_ slot: Int) -> String {
        let old = session.cameraSlots.first { $0.slot == slot }?.name ?? "", new = session.recipeEditor.content
        // A slot keeps a name you didn't touch; any other is cut to what the camera shows.
        let name = new.map { $0.name == old ? old : $0.recipe.cameraName } ?? ""
        return name == old ? "Upload the changes to C\(slot) “\(old)”?" : "Replace C\(slot) “\(old)” with “\(name)”?"
    }

    @ViewBuilder private var buttons: some View {
        let editor = session.recipeEditor, message = message
        if let message {
            Image(systemName: message.good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(message.good ? .green : .orange)
            Text(message.text).lineLimit(3).help(message.text)
            if session.slots.canUndo { Button("Undo") { session.slots.undo(session: session) }.disabled(!session.canSaveToCamera) }
        } else if editor.slot == nil {
            Button("Delete…", role: .destructive) { confirmDelete() }
            Button("Duplicate") { editor.duplicate() }
        } else {
            Button("Copy to My Recipes") { editor.duplicate() }
        }
        Spacer(minLength: 8)
        // The preview says the same.
        if message == nil, editor.slot != nil, !session.canSaveToCamera, !showPreview || session.days.isEmpty {
            Text("Connect the camera in RAW CONV. mode to upload").font(.callout).foregroundStyle(.secondary).lineLimit(2)
        }
        if editor.isChanged, !editor.isNew { Button("Revert") { editor.revert() } }
        if let slot = editor.slot {
            Button("Upload to C\(slot)") { session.slots.ask(slot) }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s")
                .disabled(!editor.isChanged || !session.canSaveToCamera)
        } else {
            Menu("Upload to") {
                ForEach(session.cameraSlots) { l in
                    if let n = l.slot { Button("C\(n)  \(l.name)") { session.slots.ask(n) } }
                }
            }
            .menuStyle(.button)
            .fixedSize()
            .disabled(!session.canSaveToCamera)
            .help(session.canSaveToCamera ? "Put this recipe into one of C1–C7" : "Connect the camera in RAW CONV. mode to upload")
            Button("Save") { editor.save() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s")
                .disabled(!editor.canSave)
        }
    }

    private var message: (text: String, good: Bool)? {
        func but(_ start: String, _ p: [String]) -> (String, Bool) { p.isEmpty ? (start + ".", true) : (start + ", but " + p.joined(separator: "; ") + ".", false) }
        return switch session.slots.phase {
        case .done(let n, let p): but("Uploaded to C\(n)", p)
        case .undone(let n, let p): but("C\(n) is back as it was", p)
        case .failed(let text): (text, false)
        default: nil
        }
    }

    private func confirmDelete() {
        let editor = session.recipeEditor
        let alert = NSAlert()
        alert.messageText = "Delete “\(editor.content?.name ?? "")”?"
        alert.informativeText = "This can't be undone. Photos that use it keep the version they have."
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard let window = NSApp.keyWindow else { return }
        alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { editor.delete() } }
    }
}
