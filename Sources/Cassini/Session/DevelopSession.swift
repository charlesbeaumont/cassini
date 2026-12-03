// The process loop for one day: walk the photos, pick a look + settings (remembered per photo), Keep or Reject,
// and when the day is decided, send it to Photos.
import AppKit
import FujiKit
import Foundation
import Observation

enum EngineChoice: String {
    case camera, simulator
}

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected(kind: String)
    case failed(String)
}

/// The look and settings of one photo.
struct Draft: Hashable {
    var slot: Int = 0
    var adjustments = Adjustments()
}

@MainActor
@Observable
final class DevelopSession {
    static let shared = DevelopSession()
    var showMore = false

    // Library
    private(set) var root: URL?
    private(set) var photos: [Photo] = []
    /// The day shown (a YYYY-MM-DD folder name).
    var day: String? { didSet { if day != oldValue { dayChanged() } } }
    var currentID: String?

    // Camera
    private(set) var connection: ConnectionState = .disconnected
    private(set) var looks: [Look] = [.sooc]
    private var engine: (any DevelopEngine)?
    var engineKind: String? { if case .connected(let k) = connection { k } else { nil } }

    // Preview
    private(set) var preview: NSImage?
    private(set) var previewIsRender = false
    private(set) var isRendering = false
    private(set) var previewError: String?
    var comparing = false

    // Status
    private(set) var banner: String?
    private(set) var toast: Toast?
    private var toastTask: Task<Void, Never>?
    private(set) var fullPending = 0
    /// Bumped whenever a record changes, so views re-read the store.
    private(set) var reviewRevision = 0

    let reviews = ReviewStore()
    let importer = ImportController()
    let sender = SendController()
    private let queue = JobQueue()
    private var cache: [String: NSImage] = [:]
    private var cacheOrder: [String] = []
    private var debounce: Task<Void, Never>?

    init() {
        queue.onChange = { [weak self] in self?.fullPending = self?.queue.fullPending ?? 0 }
    }

    // MARK: Library

    /// Opens the library root (day folders inside). Keeps the current day and photo when they still exist.
    func open(_ folder: URL) {
        root = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        reviews.forget()
        Thumbnails.shared.reset()
        photos = PhotoScanner.scan(folder)
        cache = [:]
        cacheOrder = []
        reviewRevision += 1
        if let d = day, days.contains(d) || d == Self.allPhotos { dayChanged() } else { day = days.first { dayHasWork($0) } ?? days.first }
    }

    func rescan() { if let root { open(root) } }

    /// Day folders, newest first.
    var days: [String] { Array(Set(photos.map(\.dayName))).sorted(by: >) }

    /// The sidebar's "All Photos" row: every day at once.
    static let allPhotos = "*all*"
    var isAllPhotos: Bool { day == Self.allPhotos }

    func photos(on day: String) -> [Photo] { day == Self.allPhotos ? photos : photos.filter { $0.dayName == day } }
    var dayPhotos: [Photo] { day.map(photos(on:)) ?? [] }

    func dayHasWork(_ d: String) -> Bool { _ = reviewRevision; return photos(on: d).contains { reviews.status(of: $0) != .sent } }
    func undecided(on d: String) -> Int { _ = reviewRevision; return photos(on: d).filter { reviews.status(of: $0) == .pending }.count }
    func isSent(_ d: String) -> Bool { _ = reviewRevision; return !photos(on: d).isEmpty && photos(on: d).allSatisfy { reviews.status(of: $0) == .sent } }

    private func dayChanged() {
        let list = dayPhotos
        let pending = list.filter { reviews.status(of: $0) == .pending }
        currentID = (pending.first { $0.raf != nil } ?? pending.first ?? list.first)?.id
        comparing = false
        refreshPreview()
    }

    var current: Photo? { photos.first { $0.id == currentID } }

    func status(of p: Photo) -> ReviewStatus { _ = reviewRevision; return reviews.status(of: p) }
    func entry(of p: Photo) -> ReviewEntry? { _ = reviewRevision; return reviews.entry(for: p) }

    func select(_ id: String) {
        guard id != currentID else { return }
        currentID = id
        comparing = false
        refreshPreview()
    }

    func step(_ delta: Int) {
        let list = dayPhotos
        guard let i = list.firstIndex(where: { $0.id == currentID }) else { if let f = list.first { select(f.id) }; return }
        select(list[min(max(i + delta, 0), list.count - 1)].id)
    }

    /// The next undecided photo of the day after the current one (wrapping); stays put when everything is decided.
    private func advance() {
        let list = dayPhotos
        guard let i = list.firstIndex(where: { $0.id == currentID }) else { return }
        let order = Array(list[(i + 1)...]) + Array(list[..<i])
        if let next = order.first(where: { reviews.status(of: $0) == .pending }) { select(next.id) } else { refreshPreview() }
    }

    // MARK: Camera

    private var cameraEngineStore: CameraEngine?
    /// One camera connection for the app's lifetime; import and develop share it (two would fight over the device).
    var cameraEngine: CameraEngine {
        if let e = cameraEngineStore { return e }
        let e = CameraEngine()
        cameraEngineStore = e
        return e
    }
    var engineOverride: EngineChoice?
    var preferredEngine: EngineChoice { engineOverride ?? (AppConfig.useSimulator || AppConfig.useDemo ? .simulator : .camera) }

    func connect() { connect(preferredEngine) }

    func connect(_ choice: EngineChoice) {
        let old = engine
        engine = nil
        looks = [.sooc]
        connection = .connecting
        cache = [:]
        cacheOrder = []
        Task { @MainActor in
            if old !== cameraEngineStore || choice != .camera { await old?.disconnect() }
            let e: any DevelopEngine = choice == .camera ? cameraEngine : SimulatedEngine()
            do {
                let slots = try await e.connect()
                engine = e
                looks = [.sooc] + slots
                connection = .connected(kind: e.kind)
                banner = nil
            } catch {
                connection = .failed(describe(error))
            }
            refreshPreview()
        }
    }

    // MARK: Import (USB CARD READER) → process (USB RAW CONV.)

    func startImport() {
        importer.prepare(root: root ?? AppConfig.libraryRoot, waitForCamera: preferredEngine == .camera)
    }

    func releaseCamera() async {
        guard let e = engine, e.kind == "camera" else { return }
        engine = nil
        looks = [.sooc]
        connection = .disconnected
        await e.disconnect()
    }

    func tryConnectCamera() async -> Bool {
        let e = cameraEngine
        connection = .connecting
        do {
            let slots = try await e.connect(timeout: .seconds(5))
            engine = e
            looks = [.sooc] + slots
            connection = .connected(kind: e.kind)
            cache = [:]
            cacheOrder = []
            refreshPreview()
            return true
        } catch {
            connection = .failed(describe(error))
            return false
        }
    }

    func reconnectAfterImport(selecting stem: String?) {
        if engine == nil { connect() }
        focusOnImported(stem)
    }

    /// After an import: show the day of the first new photo, on that photo.
    func focusOnImported(_ stem: String?) {
        guard let stem, let p = photos.first(where: { $0.stem == stem }) else { return }
        day = p.dayName
        select(p.id)
    }

    // MARK: Look and settings (remembered per photo, in review.json)

    var draft: Draft {
        get {
            guard let p = current, let e = entry(of: p) else { return Draft() }
            return Draft(slot: Look.slot(forLabel: e.look), adjustments: e.adjustments ?? Adjustments())
        }
        set {
            guard let p = current, status(of: p) != .sent else { return }
            let look = looks.first { $0.slot == newValue.slot } ?? .sooc
            let wasKept = status(of: p) == .kept
            reviews.update(p) { e in
                e.look = look.label
                e.lookName = look.slot == 0 ? nil : look.name
                e.recipe = look.recipe ?? (look.slot == 0 ? nil : e.recipe)
                e.adjustments = newValue.adjustments.isNeutral ? nil : newValue.adjustments
                if wasKept { e.output = nil; e.error = nil }
            }
            reviewRevision += 1
            if wasKept { scheduleFinalRender(p) }
            refreshPreview()
        }
    }

    /// The real camera needs the RAF; the simulator can work from the JPEG.
    func renderable(_ p: Photo) -> Bool { engine is SimulatedEngine ? (p.jpeg != nil || p.raf != nil) : p.raf != nil }
    var isLocked: Bool { current.map { status(of: $0) == .sent } ?? true }

    var currentLook: Look { looks.first { $0.slot == draft.slot } ?? .sooc }

    func pick(slot: Int) {
        guard !isLocked, looks.contains(where: { $0.slot == slot }) else { return }
        guard slot == 0 || current.map(renderable) == true else {
            previewError = current.map { EngineError.noRAF($0.stem).errorDescription ?? "" }
            return
        }
        var d = draft
        d.slot = slot
        draft = d
    }

    func nudgeExposure(_ steps: Int) {
        guard !isLocked, current.map(renderable) == true, engine != nil else { return }
        var d = draft
        d.adjustments.nudgeExposure(steps)
        draft = d
    }

    func resetAdjustments() {
        var d = draft
        d.adjustments = Adjustments()
        draft = d
    }

    /// What you see is just the camera JPEG (no render needed).
    var isSOOC: Bool { draft.slot == 0 && draft.adjustments.isNeutral }

    // MARK: Preview

    private func cacheKey(_ p: Photo, _ d: Draft) -> String { "\(p.id)|\(d.slot)|\(d.adjustments.hashValue)|\(engineKind ?? "")" }

    func refreshPreview() {
        debounce?.cancel()
        previewError = nil
        guard let p = current else { preview = nil; isRendering = false; return }
        let d = draft
        // A sent photo shows its final JPEG; "As shot" shows the camera JPEG; both need no camera.
        if status(of: p) == .sent || d.slot == 0 && d.adjustments.isNeutral || engine == nil || !renderable(p) {
            preview = Self.loadJPEG(p)
            previewIsRender = false
            isRendering = false
            return
        }
        let key = cacheKey(p, d)
        if let img = cache[key] {
            preview = img
            previewIsRender = true
            isRendering = false
            return
        }
        if preview == nil { preview = Self.loadJPEG(p); previewIsRender = false }
        isRendering = true
        debounce = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let self else { return }
            self.queue.enqueue(.preview) { [weak self] in await self?.renderPreview(p, d, key) }
        }
    }

    private func renderPreview(_ p: Photo, _ d: Draft, _ key: String) async {
        guard let engine, cache[key] == nil else { if currentID == p.id { refreshPreview() }; return }
        let look = looks.first { $0.slot == d.slot } ?? .sooc
        do {
            let data = try await engine.render(p, settings: look.renderSettings(d.adjustments), full: false)
            guard let img = NSImage(data: data) else { throw EngineError.unreadable(p.stem) }
            store(img, key)
        } catch {
            if currentID == p.id, cacheKey(p, draft) == key { previewError = describe(error); isRendering = false }
            if isWedge(error) { wedged() }
            return
        }
        if currentID == p.id, cacheKey(p, draft) == key {
            preview = cache[key]
            previewIsRender = true
            isRendering = false
        }
    }

    private func store(_ img: NSImage, _ key: String) {
        cache[key] = img
        cacheOrder.append(key)
        if cacheOrder.count > 80 { cache[cacheOrder.removeFirst()] = nil }
    }

    static func loadJPEG(_ p: Photo) -> NSImage? {
        if let j = p.jpeg { return NSImage(contentsOf: j) }
        if let r = p.raf, let d = try? Data(contentsOf: r), let jpg = RAFHeader.embeddedJPEG(d) { return NSImage(data: jpg) }
        return nil
    }

    // MARK: Decisions

    /// ⏎ Keep. With a look, the camera renders the full-size final JPEG in the background (developed/<same name>.JPG).
    func keep() {
        guard let p = current, !isLocked else { return }
        if !isSOOC && engine == nil { banner = "Connect the camera to render this look, or pick As shot (0) to keep the camera JPEG."; return }
        if isSOOC && p.jpeg == nil { banner = "\(p.stem) has no camera JPEG; pick a look so the camera can render one."; return }
        reviews.update(p) { e in e.status = .kept; e.decidedAt = ReviewStore.now(); e.output = nil; e.error = nil }
        reviewRevision += 1
        if !isSOOC { scheduleFinalRender(p) }
        let label = isSOOC ? "as shot" : currentLook.name + (draft.adjustments.exposure == 0 ? "" : " " + EV.label(draft.adjustments.exposure))
        flash(Toast(text: "\(p.stem) kept · \(label)", icon: "checkmark.circle.fill", tint: .kept))
        advance()
    }

    /// X Reject: moved to the Trash when the day is sent to Photos (not before).
    func reject() {
        guard let p = current, !isLocked else { return }
        reviews.update(p) { e in e.status = .rejected; e.decidedAt = ReviewStore.now() }
        reviewRevision += 1
        flash(Toast(text: "\(p.stem) rejected", icon: "xmark.circle.fill", tint: .rejected))
        advance()
    }

    /// U: back to undecided. Look and settings stay.
    func undoDecision() {
        guard let p = current, !isLocked else { return }
        reviews.update(p) { e in e.status = .pending; e.decidedAt = nil }
        reviewRevision += 1
        refreshPreview()
    }

    /// Renders the kept photo's final full-size JPEG on the camera, named exactly like its RAF.
    private func scheduleFinalRender(_ p: Photo) {
        guard let engine, let e = reviews.entry(for: p) else { return }
        let slot = Look.slot(forLabel: e.look)
        if slot == 0 && (e.adjustments ?? Adjustments()).isNeutral { return }
        let look = looks.first { $0.slot == slot } ?? Look(slot: slot, name: e.lookName ?? e.look, recipe: e.recipe)
        let settings = look.renderSettings(e.adjustments ?? Adjustments())
        queue.enqueue(.full) { [weak self] in await self?.renderFinal(p, settings, engine) }
    }

    private func renderFinal(_ p: Photo, _ settings: RenderSettings, _ engine: any DevelopEngine) async {
        // Skip if the photo changed since this job was queued (a newer job will follow).
        guard let e = reviews.entry(for: p), e.status == .kept, e.output == nil else { return }
        do {
            let data = try await engine.render(p, settings: settings, full: true)
            try FileManager.default.createDirectory(at: p.developedFolder, withIntermediateDirectories: true)
            try data.write(to: p.finalRenderURL, options: .atomic)
            reviews.update(p) { $0.output = "developed/\(p.finalRenderURL.lastPathComponent)"; $0.error = nil }
        } catch {
            reviews.update(p) { $0.error = describe(error) }
            banner = "\(p.stem): render failed — \(describe(error))"
            if isWedge(error) { wedged() }
        }
        reviewRevision += 1
    }

    /// Waits until every queued full-size render has finished (used before sending to Photos).
    func waitForRenders() async {
        while fullPending > 0 { try? await Task.sleep(for: .milliseconds(200)) }
    }

    /// Kept photos whose final render is missing (e.g. kept while the camera was away): queue them again.
    func renderMissing(on d: String) {
        for p in photos(on: d) {
            guard let e = reviews.entry(for: p), e.status == .kept, e.output == nil else { continue }
            scheduleFinalRender(p)
        }
    }

    private func wedged() {
        connection = .failed("The camera stopped answering. Switch it OFF, wait 3 s, switch it ON, then reconnect.")
        engine = nil
    }

    // MARK: Status

    func dismissBanner() { banner = nil }
    func show(_ message: String) { banner = message }

    func flash(_ t: Toast) {
        toast = t
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func touched() { reviewRevision += 1 }

    struct Tally { var kept = 0, rejected = 0, pending = 0, sent = 0 }

    func tally(_ d: String) -> Tally {
        _ = reviewRevision
        var t = Tally()
        for p in photos(on: d) {
            switch reviews.status(of: p) {
            case .kept: t.kept += 1
            case .rejected: t.rejected += 1
            case .pending: t.pending += 1
            case .sent: t.sent += 1
            }
        }
        return t
    }

    /// The short label under a filmstrip thumbnail: "C3 +⅔" for a look, nil for As shot.
    func lookLabel(_ p: Photo) -> String? {
        guard let e = entry(of: p) else { return nil }
        let ev = e.adjustments?.exposure ?? 0
        let evText = ev == 0 ? "" : " " + EV.label(ev).replacingOccurrences(of: " EV", with: "")
        if e.look == "SOOC" { return ev == 0 && !(e.adjustments?.hasOverrides ?? false) ? nil : "Edit" + evText }
        return e.look + evText
    }

    func revealLibrary() {
        let target = current?.folder ?? root ?? AppConfig.libraryRoot
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }
}

struct Toast: Equatable {
    enum Tint { case kept, rejected, sent }
    let text: String
    let icon: String
    let tint: Tint
}
