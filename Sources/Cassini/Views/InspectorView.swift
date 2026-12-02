import FujiKit
import SwiftUI

/// The right column: which look, how bright, and the decision. Plain native controls, lots of air.
struct InspectorView: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        let canRender = (session.current.map(session.renderable) ?? false) && session.engineKind != nil
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    section("Look") { looks(canRender) }
                    section("Exposure") { exposure(canRender) }
                    DisclosureGroup("More Settings", isExpanded: Bindable(session).showMore) {
                        more().padding(.top, 10)
                    }
                    .foregroundStyle(.secondary)
                    .disabled(!canRender)
                    if !canRender, session.current != nil {
                        Text(session.engineKind == nil
                             ? "Connect the camera to try looks."
                             : "This photo has no RAF, so only the camera JPEG is available.")
                            .font(.callout).foregroundStyle(.secondary)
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

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    // MARK: Looks — a radio list with Things' circles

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
                            Text(look.slot == 0 ? "0" : look.label)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.tertiary)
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
                .disabled(look.slot != 0 && !canRender)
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

    // MARK: More

    @ViewBuilder private func more() -> some View {
        let base = session.currentLook.recipe
        Form {
            Picker("Film sim", selection: binding(\.filmSim)) {
                Text(base?.filmSim.rawValue ?? "As shot").tag(FilmSimulation?.none)
                Divider()
                ForEach(FilmSimulation.allCases, id: \.self) { Text($0.rawValue).tag(FilmSimulation?.some($0)) }
            }
            halfStepper("Highlight", \.highlight, base?.highlight ?? 0, -2...4)
            halfStepper("Shadow", \.shadow, base?.shadow ?? 0, -2...4)
            intStepper("Color", \.color, base?.color ?? 0, -4...4)
            intStepper("WB red", \.wbShiftR, base?.wbShiftR ?? 0, -9...9)
            intStepper("WB blue", \.wbShiftB, base?.wbShiftB ?? 0, -9...9)
        }
        .formStyle(.columns)
        .foregroundStyle(.primary)
        if session.draft.adjustments.hasOverrides || session.draft.adjustments.exposure != 0 {
            Button("Reset to Look") { session.resetAdjustments() }
                .buttonStyle(.link)
                .padding(.top, 6)
        }
    }

    private func binding<T>(_ kp: WritableKeyPath<Adjustments, T>) -> Binding<T> {
        Binding(get: { session.draft.adjustments[keyPath: kp] },
                set: { var d = session.draft; d.adjustments[keyPath: kp] = $0; session.draft = d })
    }

    private func halfStepper(_ title: String, _ kp: WritableKeyPath<Adjustments, Double?>, _ base: Double, _ range: ClosedRange<Double>) -> some View {
        let value = session.draft.adjustments[keyPath: kp]
        return LabeledContent(title) {
            HStack(spacing: 6) {
                Text(String(format: "%+.1f", value ?? base)).monospacedDigit().foregroundStyle(value == nil ? .secondary : .primary)
                Stepper(title, value: Binding(get: { value ?? base }, set: { binding(kp).wrappedValue = $0 }), in: range, step: 0.5)
                    .labelsHidden()
            }
        }
    }

    private func intStepper(_ title: String, _ kp: WritableKeyPath<Adjustments, Int?>, _ base: Int, _ range: ClosedRange<Int>) -> some View {
        let value = session.draft.adjustments[keyPath: kp]
        return LabeledContent(title) {
            HStack(spacing: 6) {
                Text(String(format: "%+d", value ?? base)).monospacedDigit().foregroundStyle(value == nil ? .secondary : .primary)
                Stepper(title, value: Binding(get: { value ?? base }, set: { binding(kp).wrappedValue = $0 }), in: range)
                    .labelsHidden()
            }
        }
    }

    // MARK: Decision

    private var decisions: some View {
        VStack(spacing: 10) {
            Button { session.approve() } label: {
                Text(session.isSOOC ? "Keep Camera JPEG" : "Approve").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            HStack(spacing: 10) {
                // With "as shot" selected the big button already keeps the JPEG; don't offer it twice.
                if !session.isSOOC {
                    Button { session.keepJPEG() } label: { Text("Keep JPEG").frame(maxWidth: .infinity) }
                        .help("A")
                }
                Button { session.reject() } label: { Text("Reject").frame(maxWidth: .infinity) }
                    .help("X")
            }
            .buttonStyle(.bordered)
            Text("⏎ approve · A keep · X reject · U undo\n0–7 look · ← → exposure · Space compare")
                .font(.caption2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.tertiary)
        }
        .buttonBorderShape(.capsule)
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
