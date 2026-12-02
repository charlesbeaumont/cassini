// A look you can pick for a photo: the camera JPEG as shot (slot 0) or one of the camera's C1–C7 recipes,
// plus your exposure and optional overrides on top.
import FujiKit
import Foundation

struct Look: Identifiable, Hashable, Sendable {
    /// 0 = straight out of camera; 1…7 = C1…C7.
    let slot: Int
    let name: String
    let recipe: Recipe?

    var id: Int { slot }
    var label: String { slot == 0 ? "SOOC" : "C\(slot)" }
    var subtitle: String { recipe?.filmSim.rawValue ?? "Camera JPEG" }

    static let sooc = Look(slot: 0, name: "As shot", recipe: nil)

    /// "SOOC" → 0, "C3" → 3.
    static func slot(forLabel label: String?) -> Int {
        guard let label, label.hasPrefix("C"), let n = Int(label.dropFirst()), (1...7).contains(n) else { return 0 }
        return n
    }
}

/// What you changed on top of the chosen look. Every override is optional: nil keeps the recipe's (or the shot's) value.
/// Ranges are the camera's own (FujiKit `RenderSettings.validate`).
struct Adjustments: Codable, Hashable, Sendable {
    /// −2…+3 EV in ⅓ steps (the camera's push/pull range).
    var exposure: Double = 0
    // Film
    var filmSim: FilmSimulation?
    var grain: Grain?
    var colorChrome: Effect?
    var colorChromeFxBlue: Effect?
    var smoothSkin: Effect?
    // Tone
    var dynamicRange: DynamicRange?
    /// 0 Off, 1 Weak, 2 Strong. While on, the camera ignores DR, highlight and shadow.
    var dRangePriority: Int?
    var highlight: Double?
    var shadow: Double?
    // Colour
    var whiteBalance: RenderWhiteBalance?
    var kelvin: Int?
    var wbShiftR: Int?
    var wbShiftB: Int?
    var color: Int?
    var monoWarmCool: Int?
    var monoMagentaGreen: Int?
    // Detail
    var sharpness: Int?
    var noiseReduction: Int?
    var clarity: Int?

    static let none = Adjustments()
    var isNeutral: Bool { self == .none }
    var hasOverrides: Bool { var o = self; o.exposure = 0; return o != .none }

    static let exposureStep = 1.0 / 3.0
    static let exposureRange = -2.0...3.0

    mutating func nudgeExposure(_ steps: Int) {
        let thirds = (exposure * 3).rounded() + Double(steps)
        exposure = min(max(thirds / 3, Self.exposureRange.lowerBound), Self.exposureRange.upperBound)
    }

    enum CodingKeys: String, CodingKey {
        case exposure, filmSim = "film_sim", grain, colorChrome = "color_chrome", colorChromeFxBlue = "color_chrome_fx_blue"
        case smoothSkin = "smooth_skin", dynamicRange = "dynamic_range", dRangePriority = "d_range_priority", highlight, shadow
        case whiteBalance = "white_balance", kelvin, wbShiftR = "wb_shift_r", wbShiftB = "wb_shift_b", color
        case monoWarmCool = "mono_wc", monoMagentaGreen = "mono_mg", sharpness, noiseReduction = "noise_reduction", clarity
    }
}

enum EV {
    /// "+⅔ EV", "−1⅓ EV", "±0 EV".
    static func label(_ ev: Double) -> String {
        let thirds = Int((ev * 3).rounded())
        if thirds == 0 { return "±0 EV" }
        let sign = thirds > 0 ? "+" : "−"
        let whole = abs(thirds) / 3, frac = abs(thirds) % 3
        let f = ["", "⅓", "⅔"][frac]
        return "\(sign)\(whole == 0 ? "" : String(whole))\(f) EV"
    }
}

extension Look {
    /// The settings sent to the camera's RAW engine for this look + adjustments.
    func renderSettings(_ adj: Adjustments) -> RenderSettings {
        var s = recipe.map(RenderSettings.init(recipe:)) ?? RenderSettings()
        if adj.exposure != 0 { s.exposure = (adj.exposure * 3).rounded() / 3 }
        if let v = adj.filmSim { s.filmSim = v }
        if let v = adj.grain { s.grain = v }
        if let v = adj.colorChrome { s.colorChrome = v }
        if let v = adj.colorChromeFxBlue { s.colorChromeFxBlue = v }
        if let v = adj.smoothSkin { s.smoothSkin = v }
        if let v = adj.dynamicRange { s.dynamicRange = v }
        if let v = adj.dRangePriority { s.dRangePriority = v }
        if let v = adj.highlight { s.highlight = v }
        if let v = adj.shadow { s.shadow = v }
        if let v = adj.whiteBalance {
            s.whiteBalance = v
            s.kelvin = v == .mode(.kelvin) ? (adj.kelvin ?? s.kelvin ?? 5500) : nil
        } else if let k = adj.kelvin, s.whiteBalance == .mode(.kelvin) {
            s.kelvin = k
        }
        if let v = adj.wbShiftR { s.wbShiftR = v }
        if let v = adj.wbShiftB { s.wbShiftB = v }
        if let v = adj.color { s.color = v }
        if let v = adj.monoWarmCool { s.monoWarmCool = v }
        if let v = adj.monoMagentaGreen { s.monoMagentaGreen = v }
        if let v = adj.sharpness { s.sharpness = v }
        if let v = adj.noiseReduction { s.noiseReduction = v }
        if let v = adj.clarity { s.clarity = v }
        return s
    }
}
