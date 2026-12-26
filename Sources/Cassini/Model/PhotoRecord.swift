// What Cassini knows about one photo: when it was imported, the look you picked, your settings and your decision.
import FujiKit
import Foundation

enum ReviewStatus: String, Codable, Sendable {
    /// Not decided yet.
    case pending
    /// Keep: goes to Photos with its look (the camera JPEG when the look is "As shot").
    case kept
    /// Reject: moved to the Trash when the day is sent to Photos.
    case rejected
    /// In the Photos library.
    case sent
}

/// Which of the day's photos are shown. Photos already in the Photos library are only under All: nothing is left to do there.
enum PhotoFilter: CaseIterable, Sendable {
    case all, undecided, kept, rejected

    func shows(_ s: ReviewStatus) -> Bool {
        switch self {
        case .all: true
        case .undecided: s == .pending
        case .kept: s == .kept
        case .rejected: s == .rejected
        }
    }

    var title: String {
        switch self {
        case .all: "All"
        case .undecided: "To Decide"
        case .kept: "Kept"
        case .rejected: "Rejected"
        }
    }
}

/// Everything that decides how the final JPEG looks: the recipe (nil = as shot) and your changes on top.
/// The recipe itself, not a slot number, so changing C4 on the camera never changes a photo that used the old C4.
struct Finish: Codable, Hashable, Sendable {
    var recipe: Recipe?
    var extras: RecipeExtras?
    var adjustments = Adjustments()

    static let asShot = Finish()
    var isAsShot: Bool { self == .asShot }
    var renderSettings: RenderSettings { Look(source: .asShot, name: "", recipe: recipe, extras: extras).renderSettings(adjustments) }
}

struct PhotoRecord: Codable, Hashable, Sendable {
    var stem: String

    // Import
    /// The camera's name for the photo, when the file had to be saved under another one.
    var cameraStem: String?
    /// Capture time as the camera wrote it ("2026-12-25T08:47:02+02:00").
    var captured: String?
    var importedAt: String?
    /// Which of the shot's two files have been imported.
    var raw = false
    var jpeg = false

    // Edit
    var status: ReviewStatus = .pending
    /// "SOOC", "C1"…"C7" or "R:<id>" for one of My Recipes: where the look came from (`Look.id`).
    var look: String = "SOOC"
    /// Its name and recipe when you picked it.
    var lookName: String?
    var recipe: Recipe?
    /// Nil in records from before Cassini knew these settings: the photo keeps rendering as it did.
    var recipeExtras: RecipeExtras?
    var adjustments: Adjustments?
    /// What the JPEG in the day's folder was rendered with. Nil: it's the camera's own JPEG.
    var rendered: Finish?
    /// Where the camera's JPEG went when a render replaced it (in the Trash).
    var originalInTrash: String?
    /// The last render failed; the reason.
    var error: String?
    var decidedAt: String?
    var sentAt: String?
    var photosAssetID: String?

    /// Since when both files are gone from the folder. After 30 days the record goes too.
    var missingSince: String?

    init(stem: String) { self.stem = stem }

    /// How the final JPEG should look.
    var finish: Finish { Finish(recipe: recipe, extras: recipeExtras, adjustments: adjustments ?? Adjustments()) }
    /// You've done something with this photo (so an older record must not overwrite it).
    var isTouched: Bool { status != .pending || !finish.isAsShot }
}

enum Stamp {
    static func now(_ date: Date = Date()) -> String { ISO8601DateFormatter().string(from: date) }
    static func date(_ s: String?) -> Date? { s.flatMap { ISO8601DateFormatter().date(from: $0) } }
}
