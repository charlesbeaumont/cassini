// What the library already holds, and a card source that only offers what's genuinely new.
//
// FujiKit on its own never overwrites a file, but when a same-named file on disk differs from the camera's (because
// you edited it, or Cassini replaced the camera JPEG with your final render) it saves the camera's copy under a new
// name. Cassini goes further: a file name that is anywhere in the library — on disk, in an import record, or already
// sent to Photos — is never downloaded again. So nothing you've edited can be overwritten or shadowed by a duplicate.
import FujiKit
import Foundation

struct LibraryIndex: Sendable {
    /// Every camera file name the library knows ("DSCF8028.RAF"), upper-cased.
    var names: Set<String> = []
    /// The newest capture time among imported photos: where "since the last import" starts.
    var newestCapture: CaptureTime?
    /// Wall-clock time of the most recent import run.
    var lastImportAt: Date?

    static func scan(_ root: URL) -> LibraryIndex {
        var idx = LibraryIndex()
        let fm = FileManager.default
        let iso = ISO8601DateFormatter()
        guard let days = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return idx }
        for day in days {
            for f in (try? fm.contentsOfDirectory(atPath: day.path)) ?? [] { idx.names.insert(f.uppercased()) }
            let developed = day.appendingPathComponent("developed")
            for f in (try? fm.contentsOfDirectory(atPath: developed.path)) ?? [] { idx.names.insert(f.uppercased()) }
            if let data = try? Data(contentsOf: day.appendingPathComponent("manifest.json")),
               let m = try? JSONDecoder().decode(ImportManifest.self, from: data) {
                for e in m.files {
                    idx.names.insert(e.originalName.uppercased())
                    idx.names.insert(e.file.uppercased())
                    if let c = e.captured.flatMap(CaptureTime.parseISO), idx.newestCapture.map({ c > $0 }) ?? true { idx.newestCapture = c }
                    if let t = iso.date(from: e.importedAt), idx.lastImportAt.map({ t > $0 }) ?? true { idx.lastImportAt = t }
                }
            }
            // Photos removed from the folder after sending (rejected → Trash) still count as known.
            if let data = try? Data(contentsOf: day.appendingPathComponent("review.json")),
               let r = try? JSONDecoder().decode(ReviewFile.self, from: data) {
                for stem in r.entries.keys { idx.names.insert("\(stem).RAF".uppercased()); idx.names.insert("\(stem).JPG".uppercased()) }
            }
        }
        return idx
    }

    func knows(_ name: String) -> Bool { names.contains(name.uppercased()) }
}

/// Wraps the camera's card: hides files the library already knows and (optionally) photos taken before `after`.
final class GuardedSource: PhotoSource, @unchecked Sendable {
    let inner: any PhotoSource
    let index: LibraryIndex
    let after: CaptureTime?
    private(set) var hiddenKnown = 0
    private(set) var hiddenOlder = 0

    init(_ inner: any PhotoSource, index: LibraryIndex, after: CaptureTime?) {
        self.inner = inner
        self.index = index
        self.after = after
    }

    var route: ImportRoute { inner.route }

    func list(hint: ListHint) async throws -> [ImportItem] {
        let all = try await inner.list(hint: hint)
        return all.filter { item in
            if index.knows(item.name) { hiddenKnown += 1; return false }
            if let after, let taken = item.captured, taken <= after { hiddenOlder += 1; return false }
            return true
        }
    }

    func thumbnail(for item: ImportItem) async throws -> Data? { try await inner.thumbnail(for: item) }
    func read(_ item: ImportItem, offset: Int, length: Int) async throws -> Data? { try await inner.read(item, offset: offset, length: length) }
    func download(_ item: ImportItem, to destination: URL, progress: @escaping @Sendable (Int, Int?) -> Void) async throws -> Int {
        try await inner.download(item, to: destination, progress: progress)
    }
    func close() async { await inner.close() }
}

extension CaptureTime {
    /// The same moment as a Date in this Mac's time zone (for the date picker).
    var date: Date {
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day; c.hour = hour; c.minute = minute; c.second = second
        return Calendar.current.date(from: c) ?? Date()
    }
}
