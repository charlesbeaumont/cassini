// review.json, one per day folder (next to the import record, manifest.json): for every photo, the look you picked,
// your settings, and your decision. Written on every change, so nothing is lost if the app or the camera stops.
import FujiKit
import Foundation

enum ReviewStatus: String, Codable, Sendable {
    /// Not decided yet.
    case pending
    /// Keep: goes to Photos with its look (the camera JPEG when the look is "As shot").
    case kept
    /// Reject: moved to the Trash after the day is sent to Photos.
    case rejected
    /// In the Photos library. The folder now holds just the RAF and the final JPEG.
    case sent
}

struct ReviewEntry: Codable, Hashable, Sendable {
    var stem: String
    var status: ReviewStatus = .pending
    /// "SOOC" or "C1"…"C7".
    var look: String = "SOOC"
    /// The slot's name and recipe when you picked it (so the record survives later edits to the camera's slots).
    var lookName: String?
    var recipe: Recipe?
    var adjustments: Adjustments?
    /// The rendered final JPEG, relative to the day folder ("developed/DSCF2041.JPG"). Nil for "As shot" and until
    /// the render has finished.
    var output: String?
    /// The last render failed; the reason.
    var error: String?
    var decidedAt: String?
    var sentAt: String?
    var photosAssetID: String?
}

struct ReviewFile: Codable, Sendable {
    var version = 2
    var entries: [String: ReviewEntry] = [:]
}

@MainActor
final class ReviewStore {
    private var files: [URL: ReviewFile] = [:]

    static func url(for folder: URL) -> URL { folder.appendingPathComponent("review.json") }

    func entry(for photo: Photo) -> ReviewEntry? { load(photo.folder).entries[photo.stem] }
    func status(of photo: Photo) -> ReviewStatus { entry(for: photo)?.status ?? .pending }

    /// Change one photo's record, creating it on first use.
    func update(_ photo: Photo, _ body: (inout ReviewEntry) -> Void) {
        var f = load(photo.folder)
        var e = f.entries[photo.stem] ?? ReviewEntry(stem: photo.stem)
        body(&e)
        f.entries[photo.stem] = e
        files[photo.folder] = f
        save(photo.folder)
    }

    func forget() { files = [:] }

    private func load(_ folder: URL) -> ReviewFile {
        if let f = files[folder] { return f }
        let f = (try? Data(contentsOf: Self.url(for: folder))).flatMap { try? JSONDecoder().decode(ReviewFile.self, from: $0) } ?? ReviewFile()
        files[folder] = f
        return f
    }

    private func save(_ folder: URL) {
        guard let f = files[folder] else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(f) { try? data.write(to: Self.url(for: folder), options: .atomic) }
    }

    static func now() -> String { ISO8601DateFormatter().string(from: Date()) }
}
