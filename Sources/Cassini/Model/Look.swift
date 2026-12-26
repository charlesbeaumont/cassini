// A look you can pick for a photo: the camera JPEG as shot, one of the camera's C1–C7 recipes or one of your own,
// plus your exposure and optional overrides on top.
import FujiKit
import Foundation

struct Look: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        /// Straight out of camera.
        case asShot
        /// C1…C7 on the camera.
        case slot(Int)
        /// One of My Recipes.
        case saved(UUID)
    }

    let source: Source
    let name: String
    let recipe: Recipe?
    /// The settings FujiKit's Recipe leaves out. Nil when they aren't known: those then stay as shot.
    let extras: RecipeExtras?

    init(source: Source, name: String, recipe: Recipe?, extras: RecipeExtras? = nil) {
        self.source = source
        self.name = name
        self.recipe = recipe
        self.extras = extras
    }

    var content: CameraRecipe? { recipe.map { CameraRecipe(recipe: $0, extras: extras ?? RecipeExtras()) } }

    /// 0 = as shot; 1…7 = C1…C7.
    init(slot: Int, name: String, recipe: Recipe?) {
        self.init(source: slot == 0 ? .asShot : .slot(slot), name: name, recipe: recipe)
    }

    /// What a slot on the camera holds. No recipe when it uses something Cassini can't read, such as DR Auto.
    init(snapshot s: SlotSnapshot) {
        let c = s.content
        self.init(source: .slot(s.slot), name: s.name.isEmpty ? "C\(s.slot)" : s.name, recipe: c?.recipe, extras: c?.extras)
    }

    static let sooc = Look(slot: 0, name: "As shot", recipe: nil)

    /// How a photo's record names it: "SOOC", "C3" or "R:<id>".
    var id: String {
        switch source {
        case .asShot: "SOOC"
        case .slot(let n): "C\(n)"
        case .saved(let id): "R:\(id.uuidString)"
        }
    }

    static func source(of id: String?) -> Source {
        guard let id else { return .asShot }
        if id.hasPrefix("R:"), let u = UUID(uuidString: String(id.dropFirst(2))) { return .saved(u) }
        if id.hasPrefix("C"), let n = Int(id.dropFirst()), (1...7).contains(n) { return .slot(n) }
        return .asShot
    }

    /// The number key that picks it; nil for your own recipes.
    var slot: Int? {
        switch source {
        case .asShot: 0
        case .slot(let n): n
        case .saved: nil
        }
    }

    /// "As shot", "C3 Classic Neg" or your recipe's name.
    var title: String { if case .slot(let n) = source { "C\(n) \(name)" } else { name } }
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
    var whiteBalance: WhiteBalanceSetting?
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

    /// How many settings differ from the look, exposure aside.
    var overrideCount: Int {
        let changed: [Bool] = [
            filmSim != nil, grain != nil, colorChrome != nil, colorChromeFxBlue != nil, smoothSkin != nil,
            dynamicRange != nil, dRangePriority != nil, highlight != nil, shadow != nil,
            whiteBalance != nil, kelvin != nil, wbShiftR != nil, wbShiftB != nil, color != nil, monoWarmCool != nil, monoMagentaGreen != nil,
            sharpness != nil, noiseReduction != nil, clarity != nil,
        ]
        return changed.filter { $0 }.count
    }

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
        if let x = extras {
            s.smoothSkin = x.smoothSkin
            s.dRangePriority = x.dRangePriority
            if x.whitePriority == true, s.whiteBalance == .mode(.auto) { s.set(.whitePriority, kelvin: nil) }
            if (adj.filmSim ?? s.filmSim)?.isMonochrome == true {
                if x.monoWarmCool != 0 { s.monoWarmCool = x.monoWarmCool }
                if x.monoMagentaGreen != 0 { s.monoMagentaGreen = x.monoMagentaGreen }
            }
        }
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
            s.set(v, kelvin: adj.kelvin ?? s.kelvin)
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

extension Look {
    /// This recipe with your changes built in, as one of its own, and what a recipe can't hold.
    /// Nil for As shot: the camera doesn't say what it recorded, so there's nothing to start from.
    func asRecipe(_ adj: Adjustments) -> (content: CameraRecipe, leftOut: [String])? {
        guard var c = content else { return nil }
        var out: [String] = []
        if adj.exposure != 0 { out.append("Exposure") }
        if let v = adj.filmSim { c.recipe.filmSim = v }
        if let v = adj.grain { c.recipe.grain = v }
        if let v = adj.colorChrome { c.recipe.colorChrome = v }
        if let v = adj.colorChromeFxBlue { c.recipe.colorChromeFxBlue = v }
        if let v = adj.smoothSkin { c.extras.smoothSkin = v }
        if let v = adj.dynamicRange { c.recipe.dynamicRange = v }
        if let v = adj.dRangePriority { c.extras.dRangePriority = v }
        if let v = adj.highlight { c.recipe.highlight = v }
        if let v = adj.shadow { c.recipe.shadow = v }
        switch adj.whiteBalance {
        case .asShot: out.append("White Balance as shot")
        case let wb?: c.whiteBalance = wb
        case nil: break
        }
        if c.whiteBalance == .mode(.kelvin), let k = adj.kelvin { c.recipe.kelvin = k }
        if let v = adj.wbShiftR { c.recipe.wbShiftR = v }
        if let v = adj.wbShiftB { c.recipe.wbShiftB = v }
        if let v = adj.color { c.recipe.color = v }
        if let v = adj.monoWarmCool { c.extras.monoWarmCool = v }
        if let v = adj.monoMagentaGreen { c.extras.monoMagentaGreen = v }
        if let v = adj.sharpness { c.recipe.sharpness = v }
        if let v = adj.noiseReduction { c.recipe.noiseReduction = v }
        if let v = adj.clarity { c.recipe.clarity = v }
        return (c, out)
    }
}
