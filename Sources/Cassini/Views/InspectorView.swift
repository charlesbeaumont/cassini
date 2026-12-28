import FujiKit
import SwiftUI

/// The settings panel: the photo's recipe or its fine settings in two tabs, and exposure, which goes with both.
struct InspectorView: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        @Bindable var session = session
        let canRender = (session.current.map(session.renderable) ?? false) && session.engineKind != nil && !session.isLocked
        let changes = session.draft.adjustments.overrideCount
        VStack(spacing: 0) {
            Picker("Settings", selection: $session.panelTab) {
                Text("Recipes").tag(DevelopSession.PanelTab.recipes)
                Text(changes > 0 ? "Adjust · \(changes)" : "Adjust").tag(DevelopSession.PanelTab.adjust)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 12) {
                    if let n = notice(canRender) { NoticeRow(notice: n) }
                    switch session.panelTab {
                    case .recipes: recipes(canRender)
                    case .adjust: AdjustSettings().disabled(!canRender)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            exposure(canRender)
                .padding(.horizontal, 16)
                .padding(.top, 14)
            HStack(spacing: 4) {
                Button("Copy Settings") { session.copySettings() }
                    .help("C · copy this photo's recipe, changes and exposure")
                Button("Paste Settings") { session.pasteSettings() }
                    .help(session.copied.map { "V · \($0.title)" } ?? "V · copy the settings of a photo first")
                    .disabled(!session.canPasteSettings)
            }
            .buttonStyle(.accessoryBar)
            .buttonBorderShape(.capsule)
            .padding(.top, 8)
            Text("⏎ keep · X reject · U undo · 0–7 recipe · ← → exposure\n↑ ↓ photo · Space before/after · C copy · V paste · R reset")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.vertical, 12)
        }
    }

    // MARK: Why the controls are off

    struct Notice { var icon: String; var tint: Color; var title: String; var text: String }

    /// Right above the controls it's about: why they're off and what to do.
    private func notice(_ canRender: Bool) -> Notice? {
        guard let p = session.current, !canRender else { return nil }
        if session.status(of: p) == .sent {
            return Notice(icon: "photo.circle.fill", tint: .blue, title: "In Photos", text: "Its recipe can't be changed here any more.")
        }
        if p.raf == nil {
            return Notice(icon: "photo", tint: .secondary, title: "JPEG only", text: "Without a RAF, only the camera's JPEG is available.")
        }
        return switch session.connection {
        case .checking, .connected: nil
        case .importing:
            Notice(icon: "arrow.down.circle.fill", tint: .blue, title: "Importing", text: "Recipes are back once the camera is in USB RAW CONV. mode.")
        case .cardReader:
            Notice(icon: "sdcard.fill", tint: .blue, title: "Camera in card reader mode",
                   text: "To try recipes, set CONNECTION MODE to USB RAW CONV./BACKUP RESTORE.")
        case .otherMode(let mode):
            Notice(icon: "camera.fill", tint: .orange, title: "Camera in \(mode) mode",
                   text: "To try recipes, set CONNECTION MODE to USB RAW CONV./BACKUP RESTORE.")
        case .notResponding:
            Notice(icon: "exclamationmark.triangle.fill", tint: .red, title: "Camera not responding",
                   text: "Switch it off, wait 3 seconds, switch it on. Your decisions are saved.")
        case .noCamera:
            Notice(icon: "camera.fill", tint: .secondary, title: "No camera", text: "Connect it by USB in RAW CONV. mode to try recipes.")
        case .failed:
            Notice(icon: "camera.fill", tint: .orange, title: "Camera not ready", text: "Trying again…")
        }
    }

    // MARK: Recipes

    private func recipes(_ canRender: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(session.listedLooks) { LookButton(look: $0, canRender: canRender) }
            if !session.listedRecipes.isEmpty {
                Text("My Recipes").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.top, 14).padding(.bottom, 4)
                ForEach(session.listedRecipes) { LookButton(look: $0, canRender: canRender) }
            }
            Button("Edit Recipes…") { session.recipeEditor.show(session.currentLook) }
                .buttonStyle(.borderless)
                .padding(.horizontal, 8).padding(.top, 12)
        }
        .padding(.horizontal, -8)
    }

    // MARK: Exposure

    private func exposure(_ canRender: Bool) -> some View {
        let ev = session.draft.adjustments.exposure
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Exposure").foregroundStyle(.secondary)
                Text(EV.label(ev))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(ev == 0 ? .secondary : .primary)
                    .onTapGesture(count: 2) { var d = session.draft; d.adjustments.exposure = 0; session.draft = d }
                    .help("Double-click to reset")
                Spacer()
                ControlGroup {
                    Button { session.nudgeExposure(-1) } label: { Image(systemName: "minus") }
                    Button { session.nudgeExposure(1) } label: { Image(systemName: "plus") }
                }
                .controlGroupStyle(.navigation)
                .fixedSize()
                .help("← → in ⅓ steps")
            }
            Slider(value: Binding(
                get: { ev },
                set: { v in var d = session.draft; d.adjustments.exposure = (v * 3).rounded() / 3; session.draft = d }
            ), in: Adjustments.exposureRange) {
                EmptyView()
            } minimumValueLabel: {
                Text("−2").font(.caption2).foregroundStyle(.tertiary)
            } maximumValueLabel: {
                Text("+3").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .disabled(!canRender)
    }

}

struct NoticeRow: View {
    let notice: InspectorView.Notice

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: notice.icon).foregroundStyle(notice.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).fontWeight(.medium)
                Text(notice.text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

/// A row that puts a look on the photo.
struct LookButton: View {
    @Environment(DevelopSession.self) private var session
    let look: Look
    let canRender: Bool

    var body: some View {
        let selected = session.currentLook.id == look.id
        let readable = look.source == .asShot || look.recipe != nil
        Button { session.pick(look) } label: {
            LookRow(look: selected ? session.currentLook : look, selected: selected, readable: readable,
                    changed: selected && session.lookHasChanged,
                    reminder: selected ? session.savedRecipes.first { $0.look.id == look.id }?.content.reminder : nil)
        }
        .buttonStyle(.plain)
        // The chosen look stays readable without a camera; clicking it then does nothing.
        .disabled(!selected && (session.isLocked || (look.source != .asShot && (!canRender || !readable))))
    }
}

/// One look: its name and slot, and for the selected one what's in it.
struct LookRow: View {
    let look: Look
    let selected: Bool
    let readable: Bool
    let changed: Bool
    var reminder: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 9) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.5))
                    .font(.system(size: 15))
                Text(look.name)
                    .fontWeight(selected ? .medium : .regular)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(look.slot.map { $0 == 0 ? "0" : "C\($0)" } ?? "").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Group {
                if !readable {
                    Text("Uses a setting Cassini can't read yet")
                } else if selected, let r = look.recipe {
                    RecipeSummary(recipe: r, extras: look.extras)
                    if let reminder { Text(reminder) }
                    if changed {
                        Text(look.slot.map { "C\($0) on the camera has changed since. Press \($0) to use the new one." }
                             ?? "You've changed this recipe since. Click it to use the new version.")
                    }
                } else if selected {
                    Text("The photo as the camera recorded it")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 24)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .contentShape(.rect)
        .background(selected ? Color.accentColor.opacity(0.1) : .clear, in: .rect(cornerRadius: 8))
    }
}

// MARK: - Adjust

/// Every setting the camera's RAW conversion takes, in one aligned grid: name · control · reset.
/// Unchanged rows show the look's own value in grey; a changed one stands out and gets a reset arrow.
struct AdjustSettings: View {
    @Environment(DevelopSession.self) private var session

    private var recipe: Recipe? { session.currentLook.recipe }
    private var extras: RecipeExtras? { session.currentLook.extras }
    private var adj: Adjustments { session.draft.adjustments }
    private var effectiveSim: FilmSimulation? { adj.filmSim ?? recipe?.filmSim }
    private var isMono: Bool { effectiveSim?.isMonochrome ?? false }
    private var effectiveWB: WhiteBalanceSetting? { adj.whiteBalance ?? recipe?.whiteBalance(extras) }

    var body: some View {
        let changes = adj.overrideCount
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(changes == 0 ? "Same as \(session.currentLook.source == .asShot ? "shot" : session.currentLook.name)" : "\(changes) changed")
                    .foregroundStyle(.secondary)
                Spacer()
                if changes > 0, session.currentLook.recipe != nil {
                    Menu("Save As") {
                        Button("New Recipe…") { session.recipeEditor.from(session.currentLook, adj) }
                        if let n = session.currentLook.slot, session.cameraSlots.contains(where: { $0.slot == n }) {
                            Button("Changes to C\(n)…") { session.recipeEditor.update(slot: n, from: session.currentLook, adj) }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Keep this recipe with your changes")
                }
                Button("Reset All") { var d = session.draft; d.adjustments = Adjustments(exposure: d.adjustments.exposure); session.draft = d }
                    .buttonStyle(.borderless)
                    .disabled(changes == 0)
                    .help("Back to the recipe's own settings. R also resets exposure.")
            }
            .font(.callout)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                header("Film")
                choice("Simulation", \.filmSim, FilmSimulation.allCases, base: recipe?.filmSim) { $0.rawValue }
                choice("Grain", \.grain, Grain.allCases, base: recipe?.grain) { $0.rawValue }
                if !isMono {
                    choice("Color Chrome", \.colorChrome, Effect.allCases, base: recipe?.colorChrome) { $0.rawValue }
                    choice("FX Blue", \.colorChromeFxBlue, Effect.allCases, base: recipe?.colorChromeFxBlue) { $0.rawValue }
                }
                choice("Smooth Skin", \.smoothSkin, Effect.allCases, base: extras?.smoothSkin) { $0.rawValue }

                header("Tone")
                choice("Dynamic Range", \.dynamicRange, DynamicRange.allCases, base: recipe?.dynamicRange) { $0.rawValue }
                choice("D Range Priority", \.dRangePriority, [0, 1, 2], base: extras?.dRangePriority) { ["Off", "Weak", "Strong"][$0] }
                stepper("Highlight", \.highlight, -2...4, step: 0.5, base: recipe?.highlight)
                stepper("Shadow", \.shadow, -2...4, step: 0.5, base: recipe?.shadow)

                header("Color")
                choice("White Balance", \.whiteBalance, [.asShot] + WhiteBalanceSetting.forRecipes, base: recipe?.whiteBalance(extras)) { $0.shortName }
                if effectiveWB == .mode(.kelvin) {
                    intStepper("Kelvin", \.kelvin, 2500...10000, step: 100, base: recipe?.kelvin, format: { "\($0)K" })
                }
                intStepper("WB Shift Red", \.wbShiftR, -9...9, base: recipe?.wbShiftR)
                intStepper("WB Shift Blue", \.wbShiftB, -9...9, base: recipe?.wbShiftB)
                if isMono {
                    intStepper("Warm / Cool", \.monoWarmCool, -18...18, base: extras?.monoWarmCool)
                    intStepper("Magenta / Green", \.monoMagentaGreen, -18...18, base: extras?.monoMagentaGreen)
                } else {
                    intStepper("Color", \.color, -4...4, base: recipe?.color)
                }

                header("Detail")
                intStepper("Sharpness", \.sharpness, -4...4, base: recipe?.sharpness)
                intStepper("Noise Reduction", \.noiseReduction, -4...4, base: recipe?.noiseReduction)
                intStepper("Clarity", \.clarity, -5...5, base: recipe?.clarity)
            }
            if (adj.dRangePriority ?? extras?.dRangePriority ?? 0) > 0 {
                Text("D-range priority replaces dynamic range, highlight and shadow.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Rows

    private func header(_ title: String) -> some View {
        GridRow {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 8)
                .gridCellColumns(3)
        }
    }

    private func label(_ title: String, changed: Bool) -> some View {
        Text(title).font(.callout).fontWeight(changed ? .semibold : .regular)
            .foregroundStyle(changed ? .primary : .secondary).lineLimit(1)
            .frame(width: 118, alignment: .leading)
            .gridColumnAlignment(.leading)
    }

    private func reset<T>(_ kp: WritableKeyPath<Adjustments, T?>) -> some View {
        let changed = adj[keyPath: kp] != nil
        return Button { set(kp, nil) } label: {
            Image(systemName: "arrow.uturn.backward").font(.caption)
        }
        .buttonStyle(.borderless)
        .opacity(changed ? 1 : 0)
        .disabled(!changed)
        .help("Back to the recipe's value")
    }

    private func set<T>(_ kp: WritableKeyPath<Adjustments, T?>, _ v: T?) {
        var d = session.draft
        d.adjustments[keyPath: kp] = v
        session.draft = d
    }

    /// A menu of named values. The first item is "the look's own value".
    private func choice<T: Hashable>(_ title: String, _ kp: WritableKeyPath<Adjustments, T?>, _ options: [T], base: T?,
                                     _ name: @escaping (T) -> String) -> some View {
        GridRow {
            label(title, changed: adj[keyPath: kp] != nil)
            Picker(title, selection: Binding(get: { adj[keyPath: kp] }, set: { set(kp, $0) })) {
                Text(base.map { "\(name($0))" } ?? "As shot").tag(T?.none)
                Divider()
                ForEach(options, id: \.self) { Text(name($0)).tag(T?.some($0)) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .gridColumnAlignment(.trailing)
            reset(kp)
        }
    }

    private func stepper(_ title: String, _ kp: WritableKeyPath<Adjustments, Double?>, _ range: ClosedRange<Double>, step: Double,
                         base: Double?) -> some View {
        let value = adj[keyPath: kp]
        return GridRow {
            label(title, changed: adj[keyPath: kp] != nil)
            HStack(spacing: 6) {
                Text(value.map(signed) ?? base.map(signed) ?? "—")
                    .monospacedDigit()
                    .foregroundStyle(value == nil ? .secondary : .primary)
                    .frame(width: 44, alignment: .trailing)
                Stepper(title, value: Binding(get: { value ?? base ?? 0 }, set: { set(kp, $0) }), in: range, step: step)
                    .labelsHidden()
            }
            .gridColumnAlignment(.trailing)
            reset(kp)
        }
    }

    private func intStepper(_ title: String, _ kp: WritableKeyPath<Adjustments, Int?>, _ range: ClosedRange<Int>, step: Int = 1,
                            base: Int?, format: ((Int) -> String)? = nil) -> some View {
        let value = adj[keyPath: kp]
        let show: (Int) -> String = format ?? { $0 > 0 ? "+\($0)" : $0 < 0 ? "−\(-$0)" : "0" }
        let start = base.flatMap { range.contains($0) ? $0 : nil } ?? (range.contains(0) ? 0 : range.lowerBound)
        return GridRow {
            label(title, changed: adj[keyPath: kp] != nil)
            HStack(spacing: 6) {
                Text(value.map(show) ?? base.map(show) ?? "—")
                    .monospacedDigit()
                    .foregroundStyle(value == nil ? .secondary : .primary)
                    .frame(width: 56, alignment: .trailing)
                Stepper(title, value: Binding(get: { value ?? start }, set: { set(kp, $0) }), in: range, step: step)
                    .labelsHidden()
            }
            .gridColumnAlignment(.trailing)
            reset(kp)
        }
    }

    private func signed(_ v: Double) -> String {
        let s = v == v.rounded() ? String(Int(abs(v))) : String(format: "%.1f", abs(v))
        return v > 0 ? "+" + s : v < 0 ? "−" + s : "0"
    }
}

/// The selected recipe at a glance, as the camera menu would show it.
struct RecipeSummary: View {
    let recipe: Recipe
    var extras: RecipeExtras?

    var body: some View {
        let r = recipe, priority = extras?.dRangePriority ?? 0, skin = extras?.smoothSkin ?? .off
        let wb = r.whiteBalance == .kelvin ? "\(r.kelvin)K" : r.whiteBalance(extras).name
        let items: [String] = [
            r.filmSim.rawValue,
            "\(wb) R\(signed(r.wbShiftR)) B\(signed(r.wbShiftB))",
            priority > 0 ? "D Range Priority \(priority == 1 ? "Weak" : "Strong")" : r.dynamicRange.rawValue,
            priority > 0 ? nil : "H \(signed(r.highlight)) S \(signed(r.shadow))",
            r.filmSim.isMonochrome ? nil : "Color \(signed(r.color))",
            r.grain == .off ? nil : "Grain \(r.grain.rawValue)",
            r.colorChrome == .off ? nil : "CC \(r.colorChrome.rawValue)",
            r.colorChromeFxBlue == .off ? nil : "CC Blue \(r.colorChromeFxBlue.rawValue)",
            skin == .off ? nil : "Smooth Skin \(skin.rawValue)",
            r.clarity == 0 ? nil : "Clarity \(signed(r.clarity))",
        ].compactMap { $0 }
        Text(items.joined(separator: " · "))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func signed(_ v: Int) -> String { v > 0 ? "+\(v)" : v < 0 ? "−\(-v)" : "0" }
    private func signed(_ v: Double) -> String {
        let s = v == v.rounded() ? String(Int(abs(v))) : String(format: "%.1f", abs(v))
        return v > 0 ? "+" + s : v < 0 ? "−" + s : "0"
    }
}
