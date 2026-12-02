// review.json, one per day folder, next to ImportLibrary's manifest.json: what you decided for each photo.
// Written after every decision so a wedged camera or a crash never loses work.
import FujiKit
import Foundation

enum ReviewStatus: String, Codable, Sendable {
    case pending
    /// Approved with a camera render of a look.
    case approved
    /// Approved as the camera JPEG, unchanged.
    case keptJPEG = "kept_jpeg"
    case rejected
}

struct ReviewEntry: Codable, Hashable, Sendable {
    var stem: String
    var status: ReviewStatus
    /// "SOOC" or "C1"…"C7".
    var look: String?
    /// The slot's name and recipe at the moment you approved (so the record survives later slot edits).
    var lookName: String?
    var recipe: Recipe?
    var adjustments: Adjustments?
    /// Relative to the day folder, e.g. "developed/DSCF2041__C3+0.7.jpg". Set once the file is written.
    var output: String?
    /// The full render failed; the reason. Cleared on success.
    var error: String?
    var decidedAt: String
    /// "camera" or "simulated" — so a simulated preview never passes for a real render.
    var engine: String?
}

struct ReviewFile: Codable, Sendable {
    var version = 1
    var entries: [String: ReviewEntry] = [:]
}

@MainActor
final class ReviewStore {
    private var files: [URL: ReviewFile] = [:]

    static func url(for folder: URL) -> URL { folder.appendingPathComponent("review.json") }

    func entry(for photo: Photo) -> ReviewEntry? {
        load(photo.folder).entries[photo.stem]
    }

    func status(of photo: Photo) -> ReviewStatus { entry(for: photo)?.status ?? .pending }

    func set(_ entry: ReviewEntry, for photo: Photo) {
        var f = load(photo.folder)
        f.entries[photo.stem] = entry
        files[photo.folder] = f
        save(photo.folder)
    }

    func update(_ photo: Photo, _ body: (inout ReviewEntry) -> Void) {
        guard var e = entry(for: photo) else { return }
        body(&e)
        set(e, for: photo)
    }

    func clear(_ photo: Photo) {
        var f = load(photo.folder)
        f.entries[photo.stem] = nil
        files[photo.folder] = f
        save(photo.folder)
    }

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
