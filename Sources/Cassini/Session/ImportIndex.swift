// Which photos on the camera's card are new.
//
// A photo is its RAW file: the RAF's name plus when it was taken. The name alone isn't enough, because the camera's
// counter starts over after DSCF9999. The JPEG follows its RAF; it only counts by itself for a photo shot without RAW.
// So once a RAF is in the library its JPEG is never fetched again, whatever Cassini or you did with it since.
import FujiKit
import Foundation

struct ImportIndex: Sendable {
    struct Known: Sendable {
        var captured: CaptureTime?
        var raw: Bool
        var jpeg: Bool
        /// Removed from the library: neither file is wanted again.
        var gone: Bool
    }

    private var known: [String: [Known]] = [:]
    /// Everything up to this moment was imported by a run that finished.
    var completeThrough: CaptureTime?

    mutating func add(_ stem: String, _ k: Known) { known[stem.uppercased(), default: []].append(k) }

    /// Two files with one name are the same photo when taken within two days: wide enough for a listing and the file's
    /// own EXIF to disagree, far too narrow for the counter to come round again.
    static func samePhoto(_ a: CaptureTime?, _ b: CaptureTime?) -> Bool {
        guard let a, let b else { return true }
        return abs(a.date.timeIntervalSince(b.date)) <= 2 * 86_400
    }

    func knows(_ item: ImportItem) -> Bool {
        let matches = (known[item.stem] ?? []).filter { Self.samePhoto($0.captured, item.captured) }
        return matches.contains { $0.gone || (item.kind == .raw ? $0.raw : $0.jpeg) }
    }
}

/// The photos on the card, by name and time.
struct CardContents: Sendable {
    private var times: [String: [CaptureTime?]] = [:]
    private(set) var newest: CaptureTime?
    var isEmpty: Bool { times.isEmpty }

    init(_ items: [ImportItem] = []) {
        for i in items {
            times[i.stem, default: []].append(i.captured)
            if let t = i.captured, newest.map({ t > $0 }) ?? true { newest = t }
        }
    }

    func contains(_ stem: String, _ captured: CaptureTime?) -> Bool {
        (times[stem.uppercased()] ?? []).contains { ImportIndex.samePhoto($0, captured) }
    }
}

/// Wraps the camera's card: offers only files the library doesn't have, and leaves out photos from before `after`.
final class GuardedSource: PhotoSource, @unchecked Sendable {
    let inner: any PhotoSource
    let index: ImportIndex
    let after: CaptureTime?
    private(set) var card = CardContents()
    /// False when the listing stopped early, because the rest is known to be here.
    private(set) var sawWholeCard = true
    /// What the importer was offered.
    private(set) var offered: [ImportItem] = []
    /// Photos (not files) already in the library, and photos that aren't but are older than `after`.
    private(set) var knownPhotos = 0
    private(set) var olderPhotos = 0

    init(_ inner: any PhotoSource, index: ImportIndex, after: CaptureTime?) {
        self.inner = inner
        self.index = index
        self.after = after
    }

    var route: ImportRoute { inner.route }

    func list(hint: ListHint) async throws -> [ImportItem] {
        let started = ContinuousClock.now
        var items = try await newest().filter(Self.isPhoto)
        USBCamera.log.info("listed \(items.count, privacy: .public) files, whole card \(self.sawWholeCard, privacy: .public), in \(String(describing: ContinuousClock.now - started), privacy: .public)")
        // The RAF decides for the shot: give its files one time, the RAF's if it has one.
        var times: [String: [CaptureTime]] = [:]
        for i in items.sorted(by: { ($0.kind == .raw ? 0 : 1) < ($1.kind == .raw ? 0 : 1) }) {
            if let t = i.captured { times[i.stem, default: []].append(t) }
        }
        for k in items.indices where items[k].captured == nil { items[k].captured = times[items[k].stem]?.first }
        card = CardContents(items)

        offered = []
        var older = Set<String>(), knownShots = Set<String>()
        for i in items {
            if index.knows(i) { knownShots.insert(Self.shot(i)); continue }
            if let after, let t = i.captured, t < after { older.insert(Self.shot(i)); continue }
            offered.append(i)
        }
        // A photo missing only one of its files is offered, so it isn't also "already here".
        knownPhotos = knownShots.subtracting(offered.map(Self.shot)).subtracting(older).count
        olderPhotos = older.count
        return offered
    }

    static func isPhoto(_ i: ImportItem) -> Bool { [.raw, .jpeg, .heif].contains(i.kind) }

    /// The camera describes every file separately, so a full card takes long. This reads from the newest file back and
    /// stops after a run of photos that are all in the library and all from before the last complete import. It reads the
    /// whole card whenever that could miss something: the first import, "everything", nothing new at the top, files not in
    /// the order they were taken, or a counter that just started over.
    private func newest() async throws -> [ImportItem] {
        guard let after, let through = index.completeThrough else { return try await inner.list(hint: ListHint()) }
        let settled = min(after, through)
        var n = 60, seen = -1
        while true {
            let items = try await inner.list(hint: ListHint(last: n))
            if items.count == seen { return items }  // no more on the card
            seen = items.count
            let photos = items.filter(Self.isPhoto)
            let times = photos.compactMap(\.captured)
            guard zip(times, times.dropFirst()).allSatisfy({ $0 >= $1 }), !photos.contains(where: { $0.stem.hasSuffix("9999") }) else { break }
            let tail = photos.reversed().prefix { i in index.knows(i) && i.captured.map { $0 <= settled } == true }
            if tail.count >= Self.enoughKnown {
                if tail.count == photos.count { break }
                sawWholeCard = false
                return items
            }
            n *= 2
        }
        return try await inner.list(hint: ListHint())
    }

    /// Files (a RAW+JPEG photo is two) that end the walk.
    static let enoughKnown = 24

    /// One photo on the card: its name, and its day so a reused name counts separately.
    static func shot(_ i: ImportItem) -> String { "\(i.stem)|\(i.dayKey)" }

    func thumbnail(for item: ImportItem) async throws -> Data? { try await inner.thumbnail(for: item) }
    func read(_ item: ImportItem, offset: Int, length: Int) async throws -> Data? { try await inner.read(item, offset: offset, length: length) }
    func download(_ item: ImportItem, to destination: URL, progress: @escaping @Sendable (Int, Int?) -> Void) async throws -> Int {
        try await inner.download(item, to: destination, progress: progress)
    }
    func close() async { await inner.close() }
}

extension CaptureTime {
    /// The same moment as a Date in this Mac's time zone (for comparing and the date picker).
    var date: Date {
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day; c.hour = hour; c.minute = minute; c.second = second
        return Calendar.current.date(from: c) ?? Date()
    }

    /// Midday of a day folder ("2026-12-25"), for photos whose time isn't recorded.
    static func noon(of day: String) -> CaptureTime? { parseISO("\(day)T12:00:00") }
}
