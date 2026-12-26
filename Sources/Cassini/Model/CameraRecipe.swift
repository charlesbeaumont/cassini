// A recipe with every setting a C1–C7 slot holds. FujiKit's Recipe leaves out some of them; those are the extras here.
import FujiKit
import Foundation

struct RecipeExtras: Codable, Hashable, Sendable {
    var smoothSkin = Effect.off
    /// 0 Off, 1 Weak, 2 Strong. While on, the camera sets dynamic range, highlight and shadow itself.
    var dRangePriority = 0
    /// Black-and-white tint, −18…+18. Only for black-and-white film simulations.
    var monoWarmCool = 0
    var monoMagentaGreen = 0
    /// The recipe's Auto is Auto White Priority. True or nil, so records from before it existed still load and compare equal.
    var whitePriority: Bool?
}

struct CameraRecipe: Codable, Hashable, Sendable {
    var recipe: Recipe
    var extras = RecipeExtras()

    // How the recipe is meant to be shot, as recipe sites give it. Reminders only: a slot can't hold them, and no render
    // uses them.
    var isoMax: Int?
    /// In thirds of a stop. Both are set or neither is.
    private(set) var exposureFrom: Int?
    private(set) var exposureTo: Int?

    /// Choosing one end moves the other along when they'd cross; choosing none clears both.
    mutating func setExposure(from: Int?) { exposureFrom = from; exposureTo = from.map { max($0, exposureTo ?? $0) } }
    mutating func setExposure(to: Int?) { exposureTo = to; exposureFrom = to.map { min($0, exposureFrom ?? $0) } }

    /// "Exposure 0 to +1 · up to ISO 1600"
    var reminder: String? {
        func ev(_ t: Int) -> String { t == 0 ? "0" : EV.label(Double(t) / 3).replacingOccurrences(of: " EV", with: "") }
        var parts: [String] = []
        if let a = exposureFrom, let b = exposureTo { parts.append("exposure " + (a == b ? ev(a) : "\(ev(a)) to \(ev(b))")) }
        if let isoMax { parts.append("up to ISO \(isoMax)") }
        return parts.isEmpty ? nil : "Meant for " + parts.joined(separator: ", ")
    }

    var name: String { get { recipe.name } set { recipe.name = newValue } }

    /// Kelvin only counts with that white balance.
    var whiteBalance: WhiteBalanceSetting {
        get { recipe.whiteBalance(extras) }
        set {
            switch newValue {
            case .asShot: return  // a recipe has a white balance of its own
            case .mode(let m): recipe.whiteBalance = m
            case .whitePriority: recipe.whiteBalance = .auto
            }
            extras.whitePriority = newValue == .whitePriority ? true : nil
            recipe.kelvin = newValue == .mode(.kelvin) ? (recipe.kelvin == 0 ? 5500 : recipe.kelvin) : 0
        }
    }
}

extension Recipe {
    func whiteBalance(_ extras: RecipeExtras?) -> WhiteBalanceSetting {
        whiteBalance == .auto && extras?.whitePriority == true ? .whitePriority : .mode(whiteBalance)
    }
}

/// A recipe you keep in Cassini. Photos get their own copy, so changing or deleting one never changes a photo.
struct SavedRecipe: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var content: CameraRecipe

    var look: Look { Look(source: .saved(id), name: content.name, recipe: content.recipe, extras: content.extras) }
}

extension SlotSnapshot {
    var dRangePriority: Int { rawProps.first { $0.id == FujiProp.dRangePriority }?.intValue ?? 0 }

    /// What the slot holds, or nil when it uses something Cassini can't show faithfully, such as DR Auto.
    var content: CameraRecipe? {
        guard (0...2).contains(dRangePriority), let skin = Effect(level: values.smoothSkin) else { return nil }
        let whitePriority = values.whiteBalance == WhiteBalanceSetting.whitePriorityCode
        var v = values
        // With D Range Priority on, the camera reports no dynamic range of its own.
        if dRangePriority != 0, v.dynamicRange == 0 { v.dynamicRange = 1 }
        if whitePriority { v.whiteBalance = WhiteBalance.auto.code }
        guard let r = Recipe(name: name, values: v) else { return nil }
        return CameraRecipe(recipe: r, extras: RecipeExtras(smoothSkin: skin, dRangePriority: dRangePriority,
                                                            monoWarmCool: Int(values.monoWC), monoMagentaGreen: Int(values.monoMG),
                                                            whitePriority: whitePriority ? true : nil))
    }
}
