import FujiKit
import SwiftUI

/// The right column: which look, how bright, every fine setting, and the decision.
struct InspectorView: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        let canRender = (session.current.map(session.renderable) ?? false) && session.engineKind != nil && !session.isLocked
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    section("Look") { looks(canRender) }
                    section("Exposure") { exposure(canRender) }
                    DisclosureGroup(isExpanded: Bindable(session).showMore) {
                        MoreSettings().padding(.top, 10)
                    } label: {
                        Text("More Settings").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .disabled(!canRender)
                    if let note = note(canRender) {
                        Text(note).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 16)
            }
            decisions
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
        }
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
    }

    private func note(_ canRender: Bool) -> String? {
        guard let p = session.current, !canRender else { return nil }
        if session.status(of: p) == .sent { return "This photo is in Photos. Its look can't be changed here any more." }
        if p.raf == nil { return "This photo has no RAF, so only the camera JPEG is available." }
        return "Connect the camera (USB RAW CONV.) to try looks."
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    // MARK: Looks

    private func looks(_ canRender: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(session.looks) { look in
                let selected = session.draft.slot == look.slot
                Button { session.pick(slot: look.slot) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 9) {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.5))
                                .font(.system(size: 15))
                            Text(look.slot == 0 ? "As shot" : look.name)
                                .fontWeight(selected ? .medium : .regular)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(look.slot == 0 ? "0" : look.label).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                        }
                        if selected, let r = look.recipe {
                            RecipeSummary(recipe: r).padding(.leading, 24)
                        } else if selected {
                            Text("The camera JPEG, as recorded").font(.caption).foregroundStyle(.secondary).padding(.leading, 24)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .background(selected ? Color.accentColor.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(session.isLocked || (look.slot != 0 && !canRender))
            }
            if session.looks.count == 1 {
                Text("C1–C7 appear once the camera is connected.").font(.caption).foregroundStyle(.secondary).padding(.leading, 8)
            }
        }
        .padding(.horizontal, -8)
    }

    // MARK: Exposure

    private func exposure(_ canRender: Bool) -> some View {
        let ev = session.draft.adjustments.exposure
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(EV.label(ev))
                    .font(.title3.weight(.semibold))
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

    // MARK: Decision

    private var decisions: some View {
        let status = session.current.map { session.status(of: $0) } ?? .pending
        return VStack(spacing: 10) {
            if status == .sent {
                Label("In Photos", systemImage: "photo.circle.fill").foregroundStyle(.blue).frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 10) {
                    Button { session.reject() } label: {
                        Label("Reject", systemImage: "xmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(status == .rejected ? .red : nil)
                    .help("X · moved to the Trash when the day is sent to Photos")
                    Button { session.keep() } label: {
                        Label("Keep", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(status == .kept ? .green : nil)
                    .help("⏎ · goes to Photos with this look when you send the day")
                }
                .controlSize(.large)
                if status != .pending {
                    Button("Undo decision (U)") { session.undoDecision() }.buttonStyle(.link).font(.callout)
                }
            }
            Text("⏎ keep · X reject · 0–7 look · ← → exposure\n↑ ↓ photo · hold Space to compare · R reset")
                .font(.caption2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.tertiary)
        }
        .buttonBorderShape(.capsule)
    }
}

// MARK: - More Settings

/// Every setting the camera's RAW conversion takes, in one aligned grid: name · control · reset.
/// Unchanged rows show the look's own value in grey; a changed value is shown in full colour with a reset arrow.
struct MoreSettings: View {
    @Environment(DevelopSession.self) private var session

    private var recipe: Recipe? { session.currentLook.recipe }
    private var adj: Adjustments { session.draft.adjustments }
    private var effectiveSim: FilmSimulation? { adj.filmSim ?? recipe?.filmSim }
    private var isMono: Bool { effectiveSim?.isMonochrome ?? false }
    private var effectiveWB: RenderWhiteBalance? { adj.whiteBalance ?? recipe.map { .mode($0.whiteBalance) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 7) {
                header("Film")
                choice("Simulation", \.filmSim, FilmSimulation.allCases, base: recipe?.filmSim) { $0.rawValue }
                choice("Grain", \.grain, Grain.allCases, base: recipe?.grain) { $0.rawValue }
                if !isMono {
                    choice("Color Chrome", \.colorChrome, Effect.allCases, base: recipe?.colorChrome) { $0.rawValue }
                    choice("FX Blue", \.colorChromeFxBlue, Effect.allCases, base: recipe?.colorChromeFxBlue) { $0.rawValue }
                }
                choice("Smooth Skin", \.smoothSkin, Effect.allCases, base: nil) { $0.rawValue }

                header("Tone")
                choice("Dynamic Range", \.dynamicRange, DynamicRange.allCases, base: recipe?.dynamicRange) { $0.rawValue }
                choice("D Range Priority", \.dRangePriority, [0, 1, 2], base: nil) { ["Off", "Weak", "Strong"][$0] }
                stepper("Highlight", \.highlight, -2...4, step: 0.5, base: recipe?.highlight)
                stepper("Shadow", \.shadow, -2...4, step: 0.5, base: recipe?.shadow)

                header("Color")
                choice("White Balance", \.whiteBalance, [.asShot] + WhiteBalance.allCases.map { .mode($0) },
                       base: recipe.map { .mode($0.whiteBalance) }) { $0.name }
                if effectiveWB == .mode(.kelvin) {
                    intStepper("Kelvin", \.kelvin, 2500...10000, step: 100, base: recipe?.kelvin, format: { "\($0)K" })
                }
                intStepper("WB Shift Red", \.wbShiftR, -9...9, base: recipe?.wbShiftR)
                intStepper("WB Shift Blue", \.wbShiftB, -9...9, base: recipe?.wbShiftB)
                if isMono {
                    intStepper("Warm / Cool", \.monoWarmCool, -18...18, base: nil)
                    intStepper("Magenta / Green", \.monoMagentaGreen, -18...18, base: nil)
                } else {
                    intStepper("Color", \.color, -4...4, base: recipe?.color)
                }

                header("Detail")
                intStepper("Sharpness", \.sharpness, -4...4, base: recipe?.sharpness)
                intStepper("Noise Reduction", \.noiseReduction, -4...4, base: recipe?.noiseReduction)
                intStepper("Clarity", \.clarity, -5...5, base: recipe?.clarity)
            }
            if adj.hasOverrides {
                Button("Reset all to the look (R)") { session.resetAdjustments() }
                    .buttonStyle(.link)
                    .font(.callout)
                    .padding(.top, 4)
            }
            if adj.dRangePriority.map({ $0 > 0 }) == true {
                Text("D-range priority replaces dynamic range, highlight and shadow.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Rows

    private func header(_ title: String) -> some View {
        GridRow {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 6)
                .gridCellColumns(3)
        }
    }

    private func label(_ title: String) -> some View {
        Text(title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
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
        .help("Back to the look's value")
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
            label(title)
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
            label(title)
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
            label(title)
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

    var body: some View {
        let r = recipe
        let wb = r.whiteBalance == .kelvin ? "\(r.kelvin)K" : r.whiteBalance.rawValue
        let items: [String] = [
            r.filmSim.rawValue,
            "\(wb) R\(signed(r.wbShiftR)) B\(signed(r.wbShiftB))",
            r.dynamicRange.rawValue,
            "H \(signed(r.highlight)) S \(signed(r.shadow))",
            r.filmSim.isMonochrome ? nil : "Color \(signed(r.color))",
            r.grain == .off ? nil : "Grain \(r.grain.rawValue)",
            r.colorChrome == .off ? nil : "CC \(r.colorChrome.rawValue)",
            r.colorChromeFxBlue == .off ? nil : "CC Blue \(r.colorChromeFxBlue.rawValue)",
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
