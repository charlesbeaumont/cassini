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

    let store = LibraryStore()
    let importer = ImportController()
    let sender = SendController()
    private let queue = JobQueue()
    /// Moves a file to the Trash and says where it went.
    private(set) var trash: (URL) throws -> URL? = { _ in nil }
    var makeSimulator: @MainActor () -> any DevelopEngine = { SimulatedEngine() }
    private var cache: [String: NSImage] = [:]
    private var cacheOrder: [String] = []
    private var debounce: Task<Void, Never>?

    init() {
        queue.onChange = { [weak self] in self?.fullPending = self?.queue.fullPending ?? 0 }
        store.onProblem = { [weak self] in self?.banner = $0 }
    }

    // MARK: Library

    /// Opens the library root (day folders inside). Keeps the current day and photo when they still exist.
    func open(_ folder: URL) {
        root = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        trash = AppConfig.trash(for: folder)
        store.open(AppConfig.supportFolder(for: folder))
        store.absorb(folder, trash: trash)
        Thumbnails.shared.reset()
        photos = PhotoScanner.scan(folder)
        // Only a folder that can be read says anything about which photos are gone.
        if (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil { store.reconcile(with: photos) }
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

    func dayHasWork(_ d: String) -> Bool { _ = reviewRevision; return photos(on: d).contains { store.status(of: $0) != .sent } }
    func undecided(on d: String) -> Int { _ = reviewRevision; return photos(on: d).filter { store.status(of: $0) == .pending }.count }
    func isSent(_ d: String) -> Bool { _ = reviewRevision; return !photos(on: d).isEmpty && photos(on: d).allSatisfy { store.status(of: $0) == .sent } }

    private func dayChanged() {
        let list = dayPhotos
        let pending = list.filter { store.status(of: $0) == .pending }
        currentID = (pending.first { $0.raf != nil } ?? pending.first ?? list.first)?.id
        comparing = false
        refreshPreview()
    }

    var current: Photo? { photos.first { $0.id == currentID } }

    func status(of p: Photo) -> ReviewStatus { _ = reviewRevision; return store.status(of: p) }
    func entry(of p: Photo) -> PhotoRecord? { _ = reviewRevision; return store.record(for: p) }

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
        if let next = order.first(where: { store.status(of: $0) == .pending }) { select(next.id) } else { refreshPreview() }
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

    /// Connects once the camera command in progress is done. Ignored during an import, which needs the camera itself,
    /// and while already connecting.
    func connect(_ choice: EngineChoice) {
        guard !importer.isBusy, connection != .connecting else { return }
        let old = engine
        letGo(.connecting)
        Task { @MainActor in
            await queue.perform { [self] in
                if old !== cameraEngineStore || choice != .camera { await old?.disconnect() }
                let e: any DevelopEngine = choice == .camera ? cameraEngine : makeSimulator()
                do {
                    connected(e, try await e.connect())
                    banner = nil
                } catch {
                    connection = .failed(describe(error))
                }
            }
            refreshPreview()
        }
    }

    private func connected(_ e: any DevelopEngine, _ slots: [Look]) {
        engine = e
        looks = [.sooc] + slots
        connection = .connected(kind: e.kind)
        cache = [:]
        cacheOrder = []
        // Kept photos still waiting for their final JPEG (the app was quit, or the camera was away).
        renderMissing(on: Self.allPhotos)
    }

    /// Stops using the camera. Renders still waiting see there's no engine and leave their photos for later.
    private func letGo(_ state: ConnectionState) {
        engine = nil
        looks = [.sooc]
        connection = state
        cache = [:]
        cacheOrder = []
    }

    // MARK: Import (USB CARD READER) → process (USB RAW CONV.)

    func startImport() {
        guard !sender.isBusy else { return }
        importer.prepare(index: store.importIndex(photos: photos), lastImportAt: store.lastImportAt, waitForCamera: preferredEngine == .camera)
    }

    /// Frees the camera for an import, after the render or connection attempt in progress.
    func releaseCamera() async {
        letGo(.disconnected)
        await queue.perform { [self] in
            if connection != .disconnected { letGo(.disconnected) }  // an attempt that was still running got through
            await cameraEngineStore?.disconnect()
        }
    }

    func tryConnectCamera() async -> Bool {
        connection = .connecting
        let ok = await queue.perform { [self] () -> Bool in
            let e = cameraEngine
            do {
                connected(e, try await e.connect(timeout: .seconds(5)))
                return true
            } catch {
                connection = .failed(describe(error))
                return false
            }
        }
        if ok { refreshPreview() }
        return ok
    }

    func focus(on p: Photo?) {
        guard let p else { return }
        day = p.dayName
        select(p.id)
    }

    // MARK: Look and settings (remembered per photo)

    var draft: Draft {
        get {
            guard let p = current, let e = entry(of: p) else { return Draft() }
            return Draft(slot: Look.slot(forLabel: e.look), adjustments: e.adjustments ?? Adjustments())
        }
        set {
            // The look only changes to one the camera has right now. Otherwise the saved one stays, recipe included.
            let look = newValue.slot == draft.slot ? nil : looks.first { $0.slot == newValue.slot }
            guard newValue.slot == draft.slot || look != nil else { return }
            change(look, newValue.adjustments)
        }
    }

    private func change(_ look: Look?, _ adjustments: Adjustments) {
        guard let p = current, status(of: p) != .sent else { return }
        store.update(p) { e in
            if let look {
                e.look = look.label
                e.lookName = look.slot == 0 ? nil : look.name
                e.recipe = look.recipe
            }
            e.adjustments = adjustments.isNeutral ? nil : adjustments
            e.error = nil
        }
        reviewRevision += 1
        if status(of: p) == .kept { finishPhoto(p) }
        refreshPreview()
    }

    /// The real camera needs the RAF; the simulator can work from the JPEG.
    func renderable(_ p: Photo) -> Bool { engine is SimulatedEngine ? (p.jpeg != nil || p.raf != nil) : p.raf != nil }
    var isLocked: Bool { current.map { status(of: $0) == .sent } ?? true }

    /// The photo's look as saved with it, so it's right without a camera and after a slot on the camera has changed.
    var currentLook: Look {
        guard let e = current.flatMap(entry(of:)), case let slot = Look.slot(forLabel: e.look), slot != 0 else { return .sooc }
        return Look(slot: slot, name: e.lookName ?? e.look, recipe: e.recipe)
    }

    func pick(slot: Int) {
        guard !isLocked, let look = looks.first(where: { $0.slot == slot }) else { return }
        guard slot == 0 || current.map(renderable) == true else {
            previewError = current.map { EngineError.noRAF($0.stem).errorDescription ?? "" }
            return
        }
        guard slot == 0 || look.recipe != nil else {
            previewError = "\(look.label) uses a setting Cassini can't read yet, so it can't be rendered faithfully."
            return
        }
        change(look, draft.adjustments)
    }

    func nudgeExposure(_ steps: Int) {
        guard !isLocked, current.map(renderable) == true, engine != nil else { return }
        var d = draft
        d.adjustments.nudgeExposure(steps)
        draft = d
    }

    /// R: back to the look itself.
    func resetAdjustments() {
        guard !isLocked, engine != nil else { return }
        change(nil, Adjustments())
    }

    /// What you see is just the camera JPEG (no render needed).
    var isSOOC: Bool { current.map { finish(of: $0).isAsShot } ?? true }

    private func finish(of p: Photo) -> Finish { store.record(for: p)?.finish ?? .asShot }

    /// The JPEG in the day's folder is the final one: made with exactly the photo's current look and settings.
    func isFinished(_ p: Photo) -> Bool {
        guard FileManager.default.fileExists(atPath: p.jpegURL.path) else { return false }
        return (store.record(for: p)?.rendered ?? .asShot) == finish(of: p)
    }

    // MARK: Preview

    private func cacheKey(_ p: Photo) -> String { "\(p.id)|\(finish(of: p).hashValue)|\(engineKind ?? "")" }

    func refreshPreview() {
        debounce?.cancel()
        previewError = nil
        guard let p = current else { preview = nil; isRendering = false; return }
        // The JPEG on disk is the finished render: show it, with or without a camera.
        let hasRender = store.record(for: p)?.rendered != nil
        if status(of: p) == .sent || hasRender && isFinished(p) {
            show(p.jpeg.flatMap(NSImage.init(contentsOf:)), isRender: hasRender)
            return
        }
        // "As shot" is the camera's JPEG; without a camera there's nothing better to show either.
        if finish(of: p).isAsShot || engine == nil || !renderable(p) { show(original(p), isRender: false); return }
        let key = cacheKey(p)
        if let img = cache[key] { show(img, isRender: true); return }
        if preview == nil { preview = original(p); previewIsRender = false }
        isRendering = true
        debounce = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let self else { return }
            self.queue.enqueue(.preview) { [weak self] in await self?.renderPreview(p, key) }
        }
    }

    private func show(_ image: NSImage?, isRender: Bool) {
        preview = image
        previewIsRender = isRender
        isRendering = false
    }

    private func renderPreview(_ p: Photo, _ key: String) async {
        // Moved on, or changed again: a newer request follows.
        guard currentID == p.id, cacheKey(p) == key else { return }
        guard let engine, cache[key] == nil else { refreshPreview(); return }
        do {
            let data = try await engine.render(p, settings: finish(of: p).renderSettings, full: false)
            guard let img = NSImage(data: data) else { throw EngineError.unreadable(p.stem) }
            remember(img, key)
        } catch {
            if currentID == p.id, cacheKey(p) == key { previewError = describe(error); isRendering = false }
            cameraFailed(error)
            return
        }
        if currentID == p.id, cacheKey(p) == key, let img = cache[key] { show(img, isRender: true) }
    }

    private func remember(_ img: NSImage, _ key: String) {
        cache[key] = img
        cacheOrder.append(key)
        if cacheOrder.count > 80 { cache[cacheOrder.removeFirst()] = nil }
    }

    /// The photo as the camera made it. Once a render has taken the JPEG's place, that's the preview inside the RAF.
    func original(_ p: Photo) -> NSImage? {
        let e = store.record(for: p)
        if e?.rendered == nil, let j = p.jpeg { return NSImage(contentsOf: j) }
        if let r = p.raf, let jpg = RAFPreview.jpeg(r) { return NSImage(data: jpg) }
        return e?.originalInTrash.flatMap(NSImage.init(contentsOfFile:))
    }

    // MARK: Decisions

    /// ⏎ Keep. With a look, the camera renders the full-size final JPEG in the background, in place of the camera's.
    func keep() {
        guard let p = current, !isLocked else { return }
        if !isSOOC && p.raf == nil && !renderable(p) { banner = "\(p.stem) has no RAF, so only As shot (0) can be kept."; return }
        store.update(p) { e in e.status = .kept; e.decidedAt = Stamp.now(); e.error = nil }
        reviewRevision += 1
        finishPhoto(p)
        let label = isSOOC ? "as shot" : currentLook.name + (draft.adjustments.exposure == 0 ? "" : " " + EV.label(draft.adjustments.exposure))
        let later = engine == nil && !isFinished(p) ? " · renders when the camera is connected" : ""
        flash(Toast(text: "\(p.stem) kept · \(label)\(later)", icon: "checkmark.circle.fill", tint: .kept))
        advance()
    }

    /// X Reject: moved to the Trash when the day is sent to Photos (not before).
    func reject() {
        guard let p = current, !isLocked else { return }
        store.update(p) { e in e.status = .rejected; e.decidedAt = Stamp.now() }
        reviewRevision += 1
        flash(Toast(text: "\(p.stem) rejected", icon: "xmark.circle.fill", tint: .rejected))
        advance()
    }

    /// U: back to undecided. Look and settings stay.
    func undoDecision() {
        guard let p = current, !isLocked else { return }
        store.update(p) { e in e.status = .pending; e.decidedAt = nil }
        reviewRevision += 1
        refreshPreview()
    }

    /// Makes the JPEG in the day's folder match the photo's look and settings, if it doesn't already.
    private func finishPhoto(_ p: Photo) {
        guard !isFinished(p) else { return }
        if finish(of: p).isAsShot, restoreOriginal(p) { return }
        guard engine != nil else { return }  // rendered when the camera is back
        queue.enqueue(.full) { [weak self] in await self?.renderFinal(p) }
    }

    private func renderFinal(_ p: Photo) async {
        // Read everything now, not when this was queued: the photo or the camera may have changed since.
        guard let engine, store.status(of: p) == .kept, !isFinished(p) else { return }
        let finish = finish(of: p)
        do {
            let data = try await engine.render(p, settings: finish.renderSettings, full: true)
            // Changed or undone while the camera was working: this render is out of date, and a newer one is queued.
            guard store.status(of: p) == .kept, self.finish(of: p) == finish else { return }
            try place(data, finish, p)
        } catch {
            store.update(p) { $0.error = describe(error) }
            banner = "\(p.stem): render failed — \(describe(error))"
            cameraFailed(error)
        }
        reviewRevision += 1
        if currentID == p.id { refreshPreview() }
    }

    /// Puts a render in place of the photo's JPEG, under the same name. The camera's own JPEG goes to the Trash the
    /// first time; an earlier render is simply replaced.
    private func place(_ data: Data, _ finish: Finish, _ p: Photo) throws {
        guard data.starts(with: [0xFF, 0xD8]) else { throw EngineError.unreadable(p.stem) }
        let fm = FileManager.default
        let staged = p.folder.appendingPathComponent(".\(p.stem).render.jpg")
        try data.write(to: staged, options: .atomic)
        do {
            var inTrash: URL?
            if fm.fileExists(atPath: p.jpegURL.path) {
                if store.record(for: p)?.rendered == nil {
                    inTrash = try trash(p.jpegURL)
                } else {
                    try fm.removeItem(at: p.jpegURL)
                }
            }
            try fm.moveItem(at: staged, to: p.jpegURL)
            store.update(p) { e in
                e.rendered = finish
                e.error = nil
                e.jpeg = true
                if let inTrash { e.originalInTrash = inTrash.path }
            }
        } catch {
            try? fm.removeItem(at: staged)
            throw error
        }
        jpegChanged(p)
    }

    /// Back to "As shot" after a render took the JPEG's place: put the camera's JPEG back from the Trash. False when it
    /// isn't there any more; the camera then renders the shot as it recorded it.
    private func restoreOriginal(_ p: Photo) -> Bool {
        let fm = FileManager.default
        guard let e = store.record(for: p), e.rendered != nil, let path = e.originalInTrash, fm.isReadableFile(atPath: path) else { return false }
        let staged = p.folder.appendingPathComponent(".\(p.stem).original.jpg")
        do {
            try fm.moveItem(atPath: path, toPath: staged.path)
            _ = try fm.replaceItemAt(p.jpegURL, withItemAt: staged)
        } catch {
            // Back where it was, so nothing is lost.
            if fm.fileExists(atPath: staged.path) { try? fm.moveItem(atPath: staged.path, toPath: path) }
            return false
        }
        store.update(p) { e in e.rendered = nil; e.originalInTrash = nil; e.error = nil }
        jpegChanged(p)
        reviewRevision += 1
        return true
    }

    private func jpegChanged(_ p: Photo) {
        if p.jpeg == nil, let i = photos.firstIndex(where: { $0.id == p.id }) {
            photos[i] = Photo(id: p.id, stem: p.stem, folder: p.folder, jpeg: p.jpegURL, raf: p.raf, captured: p.captured)
        }
        Thumbnails.shared.refresh(p)
    }

    /// Kept photos whose final JPEG is still to be made: queue them.
    func renderMissing(on d: String) {
        for p in photos(on: d) where store.status(of: p) == .kept { finishPhoto(p) }
    }

    private func cameraFailed(_ error: any Error) {
        if isWedge(error) {
            letGo(.failed("The camera stopped answering. Switch it OFF, wait 3 s, switch it ON, then reconnect."))
        } else if isDisconnect(error) {
            letGo(.failed(describe(error)))
        }
    }

    /// Selects the photo's JPEG in a Finder window; its RAF sits right next to it.
    func showInFinder(_ p: Photo) {
        guard let file = p.jpeg ?? p.raf else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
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
            switch store.status(of: p) {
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
