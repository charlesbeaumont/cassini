// Cassini's own bookkeeping, kept out of your photo folders:
//
//   ~/Library/Application Support/Cassini/
//     Days/2026-12-25.json   one record per photo in that day's folder (look, settings, decision, import)
//     Recipes.json           My Recipes
//     Imports.json           "everything up to here is imported", and the names of photos you removed
//
// It cleans up after itself. A photo whose files are gone from the day's folder keeps its record for 30 days (as long as
// the Trash usually does, so putting it back restores your settings). Then only its name and capture time stay, so it
// isn't imported again, and those go as soon as the photo is no longer on the camera's card. So the records never
// outgrow the photos on disk plus the ones on the card.
import FujiKit
import Foundation

@MainActor
final class LibraryStore {
    struct DayFile: Codable {
        var version = 1
        var photos: [String: PhotoRecord] = [:]
    }

    struct Removed: Codable, Hashable, Sendable {
        var name: String
        var captured: String?
    }

    struct ImportMemory: Codable {
        var version = 1
        /// The newest photo on the card at the end of the last import that finished completely.
        var completeThrough: String?
        var removed: [Removed] = []
    }

    struct RecipeFile: Codable {
        var version = 1
        var recipes: [SavedRecipe] = []
    }

    static let keepMissingDays = 30.0

    private(set) var days: [String: DayFile] = [:]
    private(set) var memory = ImportMemory()
    private(set) var recipes: [SavedRecipe] = []
    private var recipesUnsaved = false
    private var folder: URL?
    /// Days whose last save failed; what's in memory is newer than the file.
    private var unsaved: Set<String> = []
    /// No Imports.json yet: this is the first time this version sees the library.
    private var isNew = false
    /// Told when something couldn't be saved or read, in words for the user.
    var onProblem: (String) -> Void = { _ in }

    private var daysFolder: URL? { folder?.appendingPathComponent("Days", isDirectory: true) }
    private var memoryURL: URL? { folder?.appendingPathComponent("Imports.json") }
    private var recipesURL: URL? { folder?.appendingPathComponent("Recipes.json") }

    // MARK: Open

    /// Reads every record in `support`. A file that can't be read is set aside, never overwritten.
    func open(_ support: URL) {
        // Reloading must not throw away changes the disk refused a moment ago.
        let kept = folder == support ? days.filter { unsaved.contains($0.key) } : [:]
        let keptRecipes = folder == support && recipesUnsaved ? recipes : nil
        folder = support
        days = [:]
        unsaved = []
        defer { for (day, f) in kept { days[day] = f; save(day: day) } }
        memory = ImportMemory()
        let fm = FileManager.default
        guard let daysFolder, let memoryURL else { return }
        for url in (try? fm.contentsOfDirectory(at: daysFolder, includingPropertiesForKeys: nil)) ?? []
        where url.pathExtension == "json" && !url.lastPathComponent.contains(".damaged-") {
            if let f: DayFile = read(url) { days[url.deletingPathExtension().lastPathComponent] = f }
        }
        isNew = !fm.fileExists(atPath: memoryURL.path)
        if let m: ImportMemory = read(memoryURL) { memory = m }
        recipes = []
        recipesUnsaved = false
        if let keptRecipes { setRecipes(keptRecipes) } else if let recipesURL, let f: RecipeFile = read(recipesURL) { recipes = f.recipes }
    }

    // MARK: My Recipes

    /// Adds a recipe, or replaces the one with the same id.
    @discardableResult
    func save(_ r: SavedRecipe) -> Bool {
        var all = recipes
        if let i = all.firstIndex(where: { $0.id == r.id }) { all[i] = r } else { all.append(r) }
        return setRecipes(all)
    }

    @discardableResult
    func deleteRecipe(_ id: UUID) -> Bool { setRecipes(recipes.filter { $0.id != id }) }

    @discardableResult
    private func setRecipes(_ all: [SavedRecipe]) -> Bool {
        recipes = all
        recipesUnsaved = !(recipesURL.map { write(RecipeFile(recipes: all), to: $0) } ?? false)
        return !recipesUnsaved
    }

    private func read<T: Decodable>(_ url: URL) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
        } catch {
            Self.setAside(url)
            onProblem("\(url.lastPathComponent) couldn't be read. It was set aside, not overwritten: \(url.deletingLastPathComponent().path)")
            return nil
        }
    }

    private static func setAside(_ url: URL) {
        let stamp = Stamp.now().replacingOccurrences(of: ":", with: "-")
        let aside = url.deletingPathExtension().appendingPathExtension("damaged-\(stamp).json")
        try? FileManager.default.moveItem(at: url, to: aside)
    }

    // MARK: Records

    func record(for photo: Photo) -> PhotoRecord? { days[photo.dayName]?.photos[photo.stem] }
    func status(of photo: Photo) -> ReviewStatus { record(for: photo)?.status ?? .pending }

    /// Change one photo's record, creating it on first use. False when it couldn't be saved.
    @discardableResult
    func update(_ photo: Photo, _ body: (inout PhotoRecord) -> Void) -> Bool {
        var r = record(for: photo) ?? PhotoRecord(stem: photo.stem)
        body(&r)
        days[photo.dayName, default: DayFile()].photos[photo.stem] = r
        return save(day: photo.dayName)
    }

    @discardableResult
    private func save(day: String) -> Bool {
        guard let daysFolder else { return false }
        let url = daysFolder.appendingPathComponent("\(day).json")
        guard let f = days[day], !f.photos.isEmpty else {
            days[day] = nil
            try? FileManager.default.removeItem(at: url)
            return true
        }
        let ok = write(f, to: url)
        if ok { unsaved.remove(day) } else { unsaved.insert(day) }
        return ok
    }

    @discardableResult
    private func saveMemory() -> Bool { memoryURL.map { write(memory, to: $0) } ?? false }

    private func write<T: Encodable>(_ value: T, to url: URL) -> Bool {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try enc.encode(value).write(to: url, options: .atomic)
            return true
        } catch {
            onProblem("Your changes couldn't be saved: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: Taking over what's in the day folders

    /// Moves bookkeeping found next to the photos into this store: the manifest.json an import leaves behind (also one
    /// that was cut short), and the review.json and developed/ folder of Cassini 0.1. A file is only removed once its
    /// contents are saved here.
    func absorb(_ root: URL, trash: (URL) throws -> URL?) {
        let fm = FileManager.default
        let folders = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        for dir in folders {
            let manifest = dir.appendingPathComponent("manifest.json"), review = dir.appendingPathComponent("review.json")
            let developed = dir.appendingPathComponent("developed", isDirectory: true)
            let hasManifest = fm.fileExists(atPath: manifest.path), hasReview = fm.fileExists(atPath: review.path)
            guard hasManifest || hasReview || fm.fileExists(atPath: developed.path) else { continue }
            var file = days[dir.lastPathComponent] ?? DayFile()

            var readManifest = false, readReview = false
            if hasManifest, let m = try? JSONDecoder().decode(ImportManifest.self, from: Data(contentsOf: manifest)) {
                for e in m.files { Self.merge(e, into: &file) }
                readManifest = true
            }
            if hasReview, let old = try? JSONDecoder().decode(LegacyReview.self, from: Data(contentsOf: review)) {
                for (stem, e) in old.entries where file.photos[stem]?.isTouched != true {
                    file.photos[stem] = e.record(keeping: file.photos[stem] ?? PhotoRecord(stem: stem))
                }
                readReview = true
            }
            days[dir.lastPathComponent] = file
            guard save(day: dir.lastPathComponent) else { continue }

            if readManifest { try? fm.removeItem(at: manifest) } else if hasManifest { unreadable(manifest) }
            if readReview { _ = try? trash(review) } else if hasReview { unreadable(review) }
            // Renders that were waiting there are made again (0.1 could leave one with outdated settings).
            if fm.fileExists(atPath: developed.path) { _ = try? trash(developed) }
        }
        // The first time, take 0.1's word for it that its imports were complete. Never again after that: a manifest found
        // later may come from an import that was cut short.
        if isNew {
            memory.completeThrough = newestCapture?.iso
            isNew = !saveMemory()
        }
    }

    private func unreadable(_ url: URL) {
        Self.setAside(url)
        onProblem("\(url.lastPathComponent) in \(url.deletingLastPathComponent().lastPathComponent) couldn't be read. It was set aside in the same folder.")
    }

    private static func merge(_ e: ImportManifest.Entry, into file: inout DayFile) {
        let stem = (e.file as NSString).deletingPathExtension
        let camera = (e.originalName as NSString).deletingPathExtension
        var r = file.photos[stem] ?? PhotoRecord(stem: stem)
        if camera.caseInsensitiveCompare(stem) != .orderedSame { r.cameraStem = camera }
        r.captured = r.captured ?? e.captured
        r.importedAt = r.importedAt ?? e.importedAt
        if ImportFileKind(filename: e.originalName) == .raw { r.raw = true } else { r.jpeg = true }
        file.photos[stem] = r
    }

    // MARK: Cleaning up

    /// Compares the records with the photos on disk (see the top of this file). Call after every scan of the library.
    /// An empty library says nothing: more likely the folder was moved than that every photo was deleted.
    func reconcile(with photos: [Photo], now: Date = Date()) {
        guard !photos.isEmpty else { return }
        let present = Dictionary(grouping: photos, by: \.dayName).mapValues { Set($0.map(\.stem)) }
        var forgot = false
        for day in Array(days.keys) {
            guard var file = days[day] else { continue }
            var changed = false
            for (stem, r) in file.photos {
                if present[day]?.contains(stem) == true {
                    if r.missingSince != nil { file.photos[stem]?.missingSince = nil; changed = true }
                } else if let since = Stamp.date(r.missingSince) {
                    guard now.timeIntervalSince(since) > Self.keepMissingDays * 86_400 else { continue }
                    file.photos[stem] = nil
                    if r.raw || r.jpeg { memory.removed.append(Removed(name: r.cameraStem ?? stem, captured: r.captured)); forgot = true }
                    changed = true
                } else {
                    file.photos[stem]?.missingSince = Stamp.now(now)
                    changed = true
                }
            }
            // Names are saved before the records that held them go.
            if forgot, !saveMemory() { return }
            if changed { days[day] = file; save(day: day) }
        }
    }

    // MARK: Import

    private var newestCapture: CaptureTime? {
        days.values.lazy.flatMap(\.photos.values).compactMap { $0.captured.flatMap(CaptureTime.parseISO) }.max()
    }

    var lastImportAt: Date? { days.values.lazy.flatMap(\.photos.values).compactMap { Stamp.date($0.importedAt) }.max() }

    /// What an import needs to know, as a copy it can use off the main actor.
    func importIndex(photos: [Photo]) -> ImportIndex {
        var idx = ImportIndex()
        idx.completeThrough = memory.completeThrough.flatMap(CaptureTime.parseISO)
        for (day, file) in days {
            for (stem, r) in file.photos where r.raw || r.jpeg {
                idx.add(r.cameraStem ?? stem, .init(captured: r.captured.flatMap(CaptureTime.parseISO) ?? .noon(of: day),
                                                    raw: r.raw, jpeg: r.jpeg, gone: r.missingSince != nil))
            }
        }
        // Files put in a day folder by hand have no import record.
        for p in photos where record(for: p).map({ $0.raw || $0.jpeg }) != true {
            idx.add(p.stem, .init(captured: .noon(of: p.dayName), raw: p.raf != nil, jpeg: p.jpeg != nil, gone: false))
        }
        for r in memory.removed { idx.add(r.name, .init(captured: r.captured.flatMap(CaptureTime.parseISO), raw: true, jpeg: true, gone: true)) }
        return idx
    }

    /// After an import. `newest` is the newest photo on the card; only a complete import moves the mark. `card` is what's on
    /// the card, or nil when only part of it was read.
    func importFinished(complete: Bool, newest: CaptureTime?, card: CardContents?) {
        if complete, let newest, memory.completeThrough.flatMap(CaptureTime.parseISO).map({ newest > $0 }) ?? true {
            memory.completeThrough = newest.iso
        }
        // Removed photos that have left the card can't come back, so there's nothing left to remember.
        if let card, !card.isEmpty { memory.removed.removeAll { !card.contains($0.name, $0.captured.flatMap(CaptureTime.parseISO)) } }
        saveMemory()
    }
}

/// review.json as Cassini 0.1 wrote it.
private struct LegacyReview: Decodable {
    struct Entry: Decodable {
        var status: ReviewStatus
        var look: String
        var lookName: String?
        var recipe: Recipe?
        var adjustments: Adjustments?
        var decidedAt: String?
        var sentAt: String?
        var photosAssetID: String?

        func record(keeping r: PhotoRecord) -> PhotoRecord {
            var r = r
            r.status = status
            r.look = look
            r.lookName = lookName
            r.recipe = look == "SOOC" ? nil : recipe
            r.adjustments = adjustments
            r.decidedAt = decidedAt
            r.sentAt = sentAt
            r.photosAssetID = photosAssetID
            // 0.1 moved the final render into the day's folder when it sent the photo.
            if status == .sent, !r.finish.isAsShot { r.rendered = r.finish }
            return r
        }
    }

    var entries: [String: Entry]
}
