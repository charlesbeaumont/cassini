// White balance with the one mode FujiKit's list leaves out: Auto White Priority. The camera's code for it is sent as is.
import FujiKit
import Foundation

enum WhiteBalanceSetting: Codable, Hashable, Sendable {
    /// As the photo was taken. Only for photos, not for recipes.
    case asShot
    case mode(WhiteBalance)
    case whitePriority

    /// The camera's code (D199 in a slot, "WB mode" in a RAW conversion).
    static let whitePriorityCode = Int(LiveWB.autoWhitePriority.rawValue)

    /// What a recipe can have, in the order of the camera's menu.
    static let forRecipes: [WhiteBalanceSetting] = [.mode(.auto), .whitePriority] + WhiteBalance.allCases.filter { $0 != .auto }.map { .mode($0) }

    init?(code: Int) {
        if code == Self.whitePriorityCode { self = .whitePriority } else if let m = WhiteBalance(code: code) { self = .mode(m) } else { return nil }
    }

    var name: String {
        switch self {
        case .asShot: "As Shot"
        case .mode(.autoAmbience): "Auto Ambience Priority"
        case .mode(let m): m.rawValue
        case .whitePriority: "Auto White Priority"
        }
    }

    /// For the narrow Adjust panel.
    var shortName: String {
        switch self {
        case .whitePriority: "White Priority"
        case .mode(.autoAmbience): "Ambience Priority"
        default: name
        }
    }

    // Records hold FujiKit's names, as they did before this type existed.
    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if try c.decode(String.self) == Self.whitePriority.name { self = .whitePriority; return }
        switch try c.decode(RenderWhiteBalance.self) {
        case .asShot: self = .asShot
        case .mode(let m): self = .mode(m)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .asShot: try c.encode(RenderWhiteBalance.asShot)
        case .mode(let m): try c.encode(RenderWhiteBalance.mode(m))
        case .whitePriority: try c.encode(name)
        }
    }
}

extension RenderSettings {
    /// Sets the mode, with its Kelvin if it has one.
    mutating func set(_ wb: WhiteBalanceSetting, kelvin k: Int?) {
        let index = String(D185Layout.full.whiteBalance)
        raw?[index] = nil
        if raw?.isEmpty == true { raw = nil }
        switch wb {
        case .asShot: whiteBalance = .asShot
        case .mode(let m): whiteBalance = .mode(m)
        case .whitePriority:
            // Auto switches the profile from "as shot" to a chosen mode; the code itself then replaces Auto's.
            whiteBalance = .mode(.auto)
            raw = (raw ?? [:]).merging([index: WhiteBalanceSetting.whitePriorityCode]) { $1 }
        }
        kelvin = wb == .mode(.kelvin) ? k ?? 5500 : nil
    }
}
