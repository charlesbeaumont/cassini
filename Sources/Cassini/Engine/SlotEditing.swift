// Changing C1–C7 on the camera. The only code in Cassini that writes camera settings, and only after you confirm on the
// Recipes page. It touches one slot: read it (settings a recipe doesn't cover stay, and Undo needs it), write it, read it.
import FujiKit
import Foundation

/// An engine that can read and write the camera's custom slots.
protocol SlotEditor: DevelopEngine {
    /// Refuses a camera that isn't verified for writing.
    func readSlot(_ n: Int) async throws -> SlotSnapshot
    /// Makes a slot hold exactly this.
    func writeSlot(_ s: SlotSnapshot) async throws
}

/// The same steps for the real camera and for the tests' stand-in.
struct CameraSlots: Sendable {
    let camera: FujiCamera

    func read(_ n: Int) async throws -> SlotSnapshot {
        let info = await camera.deviceInfo
        // FujiKit has verified more models, but Cassini's menus and settings are the X100VI's.
        guard CameraCompatibility.modelKey(info.model) == "X100VI",
              CameraCompatibility.usbWriteStatus(model: info.model, firmware: info.deviceVersion) == .verified else {
            throw CameraError.invalid("Uploading isn't verified for the \(info.model) with firmware \(info.deviceVersion), so Cassini doesn't write to it.")
        }
        return try await camera.readSlot(n)
    }

    /// FujiKit's way of putting a slot back: unlike its recipe writer, it covers every setting.
    func write(_ s: SlotSnapshot) async throws {
        let r = try await camera.restore([s])
        USBCamera.log.info("C\(s.slot, privacy: .public) written: \(r.flatMap(\.hints).joined(separator: "; "), privacy: .public)")
    }
}

/// One setting of a slot, in words.
struct SlotLine: Equatable, Sendable {
    var label: String
    var value: String
}

extension SlotSnapshot {
    /// Everything a slot holds that the camera uses, in the camera menu's order.
    var lines: [SlotLine] {
        let f = SlotFields(snapshot: self), color = !f.isMonochrome
        func n(_ v: Double) -> String { (v > 0 ? "+" : v < 0 ? "−" : "") + (v == v.rounded() ? String(Int(abs(v))) : String(abs(v))) }
        var out = [SlotLine(label: "Name", value: f.name.isEmpty ? "No name" : f.name), SlotLine(label: "Film Simulation", value: f.filmSim)]
        if f.isMonochrome {
            out.append(SlotLine(label: "Tint", value: "WC \(n(values.monoWC)) MG \(n(values.monoMG))"))
        }
        out.append(SlotLine(label: "Grain Effect", value: f.grain))
        if color {
            out.append(SlotLine(label: "Color Chrome Effect", value: f.colorChrome))
            out.append(SlotLine(label: "Color Chrome FX Blue", value: f.colorChromeFxBlue))
        }
        out += [
            SlotLine(label: "Smooth Skin", value: f.smoothSkin),
            SlotLine(label: "White Balance", value: f.kelvin.map { "\($0)K" } ?? WhiteBalanceSetting(code: values.whiteBalance)?.name ?? f.whiteBalance),
            SlotLine(label: "WB Shift", value: "R\(n(Double(f.wbShiftR))) B\(n(Double(f.wbShiftB)))"),
            SlotLine(label: "D Range Priority", value: [0: "Off", 1: "Weak", 2: "Strong"][dRangePriority] ?? "Auto"),
        ]
        // While it's on, the camera sets these three itself.
        if dRangePriority == 0 {
            out += [
                SlotLine(label: "Dynamic Range", value: f.dynamicRange == "Auto/Unknown" ? "Auto" : f.dynamicRange),
                SlotLine(label: "Highlight", value: n(f.highlight)), SlotLine(label: "Shadow", value: n(f.shadow)),
            ]
        }
        if color { out.append(SlotLine(label: "Color", value: n(f.color))) }
        return out + [
            SlotLine(label: "Sharpness", value: n(f.sharpness)), SlotLine(label: "Noise Reduction", value: n(Double(f.noiseReduction))),
            SlotLine(label: "Clarity", value: n(f.clarity)),
        ]
    }

    /// What this slot should hold after `new` is written into it. Settings that don't go with it stay as they were.
    func with(_ new: CameraRecipe) -> SlotSnapshot {
        var props = rawProps
        func set(_ id: UInt16, _ bytes: Data) {
            if let i = props.firstIndex(where: { $0.id == id }) { props[i] = RawProp(id: id, bytes: bytes) } else { props.append(RawProp(id: id, bytes: bytes)) }
        }
        var v = PresetValues(recipe: new.recipe)
        v.smoothSkin = new.extras.smoothSkin.level
        if new.whiteBalance == .whitePriority { v.whiteBalance = WhiteBalanceSetting.whitePriorityCode }
        for w in SlotEncoder.writes(for: v, base: rawProps) { set(w.propID, w.bytes) }
        set(FujiProp.dRangePriority, PTPPack.u16(new.extras.dRangePriority))
        if new.recipe.filmSim.isMonochrome {
            // The writer leaves these out for black and white; putting back a whole slot includes them.
            set(FujiProp.wbShiftR, PTPPack.i16(new.recipe.wbShiftR))
            set(FujiProp.wbShiftB, PTPPack.i16(new.recipe.wbShiftB))
            set(FujiProp.monoWarmCool, PTPPack.i16(new.extras.monoWarmCool * 10))
            set(FujiProp.monoMagentaGreen, PTPPack.i16(new.extras.monoMagentaGreen * 10))
        }
        // A name you didn't touch stays, even one the camera made longer than Cassini would.
        return SlotSnapshot(slot: slot, name: new.name == name && !name.isEmpty ? name : new.recipe.cameraName, rawProps: props)
    }

    /// Same name and the same settings. Grain Off has three codes that mean the same.
    func holdsTheSame(as other: SlotSnapshot) -> Bool {
        func content(_ s: SlotSnapshot) -> [UInt16: Data] {
            var d = Dictionary(s.rawProps.map { ($0.id, $0.bytes) }, uniquingKeysWith: { _, last in last })
            if let g = d[FujiProp.grain], [6, 7].map({ PTPPack.u16($0) }).contains(g) { d[FujiProp.grain] = PTPPack.u16(1) }
            if s.dRangePriority != 0 { for id in [FujiProp.dynamicRange, FujiProp.highlight, FujiProp.shadow] { d[id] = nil } }
            return d
        }
        return name == other.name && content(self) == content(other)
    }

    /// The settings that differ, with this slot's value first.
    func differences(to other: SlotSnapshot) -> [(label: String, from: String?, to: String?)] {
        let a = lines, b = other.lines
        var labels = a.map(\.label)
        for (i, l) in b.enumerated() where !labels.contains(l.label) { labels.insert(l.label, at: min(i, labels.count)) }
        return labels.compactMap { l in
            let x = a.first { $0.label == l }?.value, y = b.first { $0.label == l }?.value
            return x == y ? nil : (l, x, y)
        }
    }
}

extension Recipe {
    /// The name as the camera can show it: 14 plain characters.
    var cameraName: String {
        let n = Recipe.slotName(name)
        return n == Recipe.slotName("") ? String(filmSim.rawValue.prefix(14)) : n
    }
}

enum SlotContent: Sendable {
    case recipe(CameraRecipe)
    /// The slot as it was, for Undo.
    case saved(SlotSnapshot)

    func expected(on now: SlotSnapshot) -> SlotSnapshot {
        switch self {
        case .recipe(let r): now.with(r)
        case .saved(let s): s
        }
    }
}

/// It stopped halfway: the slot may be partly changed.
struct SlotInterrupted: Error {
    let before: SlotSnapshot
    let cause: any Error
}

struct SlotResult: Sendable {
    var before: SlotSnapshot
    var after: SlotSnapshot
    /// What the camera did differently, in words. Empty: the slot holds exactly what it should.
    var problems: [String]
}

extension SlotEditor {
    func put(_ content: SlotContent, in slot: Int) async throws -> SlotResult {
        let before = try await readSlot(slot)
        let want = content.expected(on: before)
        do {
            try await writeSlot(want)
            let after = try await readSlot(slot)
            return SlotResult(before: before, after: after, problems: want.problems(readingBack: after))
        } catch {
            throw SlotInterrupted(before: before, cause: error)
        }
    }
}

private extension SlotSnapshot {
    func problems(readingBack got: SlotSnapshot) -> [String] {
        let out = differences(to: got).map { d in
            let why = switch d.label {
            case "Dynamic Range": " (its ISO is set too low)"
            case "Clarity": " (it only takes clarity in single-shot drive mode)"
            default: ""
            }
            return "\(d.label) is \(d.to ?? "not used") instead of \(d.from ?? "not used")\(why)"
        }
        return out.isEmpty && !holdsTheSame(as: got) ? ["a setting that isn't in use reads back differently"] : out
    }
}
