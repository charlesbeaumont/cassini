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
}

/// What you changed on top of the chosen look. Every override is optional: nil keeps the recipe's value.
struct Adjustments: Codable, Hashable, Sendable {
    /// −2…+3 EV in ⅓ steps (the camera's push/pull range).
    var exposure: Double = 0
    var highlight: Double?
    var shadow: Double?
    var color: Int?
    var wbShiftR: Int?
    var wbShiftB: Int?
    var filmSim: FilmSimulation?

    static let none = Adjustments()
    var isNeutral: Bool { self == .none }
    var hasOverrides: Bool { highlight != nil || shadow != nil || color != nil || wbShiftR != nil || wbShiftB != nil || filmSim != nil }

    static let exposureStep = 1.0 / 3.0
    static let exposureRange = -2.0...3.0

    mutating func nudgeExposure(_ steps: Int) {
        let thirds = (exposure * 3).rounded() + Double(steps)
        exposure = min(max(thirds / 3, Self.exposureRange.lowerBound), Self.exposureRange.upperBound)
    }

    enum CodingKeys: String, CodingKey {
        case exposure, highlight, shadow, color
        case wbShiftR = "wb_shift_r", wbShiftB = "wb_shift_b", filmSim = "film_sim"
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

    /// File-name safe: "+0.7", "-1.3".
    static func short(_ ev: Double) -> String {
        String(format: "%+.1f", ev).replacingOccurrences(of: "+0.0", with: "0")
    }
}

extension Look {
    /// The settings sent to the camera's RAW engine for this look + adjustments.
    func renderSettings(_ adj: Adjustments) -> RenderSettings {
        var s = recipe.map(RenderSettings.init(recipe:)) ?? RenderSettings()
        if adj.exposure != 0 { s.exposure = (adj.exposure * 3).rounded() / 3 }
        if let v = adj.highlight { s.highlight = v }
        if let v = adj.shadow { s.shadow = v }
        if let v = adj.color { s.color = v }
        if let v = adj.wbShiftR { s.wbShiftR = v }
        if let v = adj.wbShiftB { s.wbShiftB = v }
        if let v = adj.filmSim { s.filmSim = v }
        return s
    }
}
