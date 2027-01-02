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
    /// Nothing on USB: unplugged, switched off or asleep.
    case noCamera
    /// It just arrived; finding out what mode it's in.
    case checking
    /// Ready to render (USB RAW CONV., or the simulator).
    case connected(kind: String)
    /// USB CARD READER: can import, can't render.
    case cardReader
    case otherMode(String)
    /// An import is using it.
    case importing
    /// It has to be switched off and on.
    case notResponding
    /// It's there but gave no clear answer; Cassini keeps trying.
    case failed(String)
}

/// The settings of one photo, on top of its look.
struct Draft: Hashable {
    var adjustments = Adjustments()
}

@MainActor
@Observable
final class DevelopSession {
    static let shared = DevelopSession()
    /// The settings panel's tab.
    enum PanelTab: Hashable { case recipes, adjust }
    var panelTab = PanelTab.recipes

    // Library
    private(set) var root: URL?
    private(set) var photos: [Photo] = []
    /// The day shown (a YYYY-MM-DD folder name).
    var day: String? { didSet { if day != oldValue { filter = .all; dayChanged() } } }
    private(set) var filter = PhotoFilter.all
    private(set) var currentID: String?
    /// The last decision, while you're still on the photo it moved you to: U takes it back.
    @ObservationIgnored private var lastDecision: (id: String, status: ReviewStatus, at: String?)?

    // Camera
    private(set) var connection: ConnectionState = .noCamera
    private(set) var looks: [Look] = [.sooc]
    /// C1–C7 as last read. They stay when the camera leaves, so the Recipes page keeps showing them.
    private(set) var cameraSlots: [Look] = []
    private var engine: (any DevelopEngine)?
    var engineKind: String? { if case .connected(let k) = connection { k } else { nil } }

    // Preview
    private(set) var preview: NSImage?
    private(set) var previewIsRender = false
    private(set) var isRendering = false
    private(set) var previewError: String?
    /// The current photo as the camera made it, once there's a render to compare it with.
    private var before: (id: String, image: NSImage)?
    private var wantsBefore = false
    @ObservationIgnored private var spaceDown: (at: TimeInterval, was: Bool)?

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
    @ObservationIgnored private(set) lazy var recipeEditor = RecipeEditor(self)
    @ObservationIgnored private(set) lazy var recipePreview = RecipePreview(self)
    let slots = SlotController()
    private let queue = JobQueue()
    /// Moves a file to the Trash and says where it went.
    private(set) var trash: (URL) throws -> URL? = { _ in nil }
    var makeSimulator: @MainActor () -> any DevelopEngine = { SimulatedEngine() }
    var makeCamera: @MainActor () -> any CameraDriver = { CameraEngine() }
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
    /// The day's photos the filter lets through: the film strip, and what ↑ and ↓ go through.
    var shownPhotos: [Photo] { filter == .all ? dayPhotos : dayPhotos.filter { filter.shows(status(of: $0)) } }

    /// A click on All, To Decide, Kept or Rejected.
    func toggleFilter(_ choice: PhotoFilter) { setFilter(filter.toggling(choice)) }

    /// Stays on the photo you're looking at when it's still shown.
    func setFilter(_ f: PhotoFilter) {
        guard f != filter else { return }
        filter = f
        let list = shownPhotos
        if !list.contains(where: { $0.id == currentID }) { go(to: list.first?.id) }
        lastDecision = nil
    }

    func dayHasWork(_ d: String) -> Bool { _ = reviewRevision; return photos(on: d).contains { store.status(of: $0) != .sent } }
    func undecided(on d: String) -> Int { _ = reviewRevision; return photos(on: d).filter { store.status(of: $0) == .pending }.count }
    func isSent(_ d: String) -> Bool { _ = reviewRevision; return !photos(on: d).isEmpty && photos(on: d).allSatisfy { store.status(of: $0) == .sent } }

    private func dayChanged() {
        lastDecision = nil
        if shownPhotos.isEmpty { filter = .all }
        let list = shownPhotos
        if filter != .all, list.contains(where: { $0.id == currentID }) { go(to: currentID); return }
        let pending = list.filter { store.status(of: $0) == .pending }
        go(to: (pending.first { $0.raf != nil } ?? pending.first ?? list.first)?.id)
    }

    private func go(to id: String?) {
        currentID = id
        wantsBefore = false
        spaceDown = nil
        before = nil
        refreshPreview()
    }

    var current: Photo? { photos.first { $0.id == currentID } }

    func status(of p: Photo) -> ReviewStatus { _ = reviewRevision; return store.status(of: p) }
    func entry(of p: Photo) -> PhotoRecord? { _ = reviewRevision; return store.record(for: p) }

    func select(_ id: String) {
        guard id != currentID else { return }
        lastDecision = nil
        go(to: id)
    }

    func step(_ delta: Int) {
        let list = shownPhotos
        guard let i = list.firstIndex(where: { $0.id == currentID }) else { if let f = list.first { select(f.id) }; return }
        select(list[min(max(i + delta, 0), list.count - 1)].id)
    }

    /// After a decision on `p`. Normally the next undecided photo of the day (wrapping), or stay put when everything is
    /// decided. While reviewing only kept or rejected photos, the next one of those. `list` is what was shown before the decision.
    private func advance(from p: Photo, in list: [Photo]) {
        guard let i = list.firstIndex(where: { $0.id == p.id }) else { return }
        let later = list[(i + 1)...], earlier = list[..<i]
        let stay = filter.shows(store.status(of: p)) ? p : nil
        if filter.shows(.pending), let next = (Array(later) + earlier).first(where: { store.status(of: $0) == .pending }) {
            go(to: next.id)
        } else if filter.shows(.pending), let stay {
            go(to: stay.id)
        } else {
            go(to: (later.first ?? stay ?? earlier.last)?.id)
        }
    }

    // MARK: Camera

    /// One camera connection for the app's lifetime; import and develop share it (two would fight over the device).
    @ObservationIgnored private(set) lazy var camera: any CameraDriver = makeCamera()
    @ObservationIgnored private lazy var monitor = CameraMonitor(
        link: camera.link,
        check: { [weak self] first in await self?.checkCamera(first) ?? .hung },
        left: { [weak self] in self?.cameraLeft() })
    /// The camera (by arrival) whose failed renders have been tried again.
    @ObservationIgnored private var retriedArrival = 0
    @ObservationIgnored private var timeouts = 0
    var engineOverride: EngineChoice?
    var preferredEngine: EngineChoice { engineOverride ?? (AppConfig.useSimulator || AppConfig.useDemo ? .simulator : .camera) }

    /// Starts watching the camera (or starts the simulator). Later calls, from the reconnect button, look again right away
    /// and re-read C1–C7.
    func connect() {
        guard !importer.isBusy else { return }
        if preferredEngine == .camera {
            timeouts = 0
            retriedArrival = 0
            monitor.start()
        } else {
            connectSimulator()
        }
    }

    private func connectSimulator() {
        guard connection != .checking else { return }
        letGo(.checking)
        let e = makeSimulator()
        Task { @MainActor in
            await queue.perform { [self] in
                do { connected(e, try await e.connect(), failedToo: true) } catch { connection = .failed(describe(error)) }
            }
            refreshPreview()
        }
    }

    /// For the self-test's screenshots.
    func pretend(_ state: ConnectionState) { letGo(state); refreshPreview() }

    /// For tests: don't wait between tries.
    func fastRetries() { monitor.retry = [0.005] }

    /// One look at the camera, after the command in progress. Everything it finds ends up in `connection`.
    private func checkCamera(_ first: Bool) async -> CameraMonitor.Outcome {
        let before = connection
        // While retrying, the status keeps saying what's wrong instead of flickering.
        if first, engine == nil { connection = .checking }
        let outcome = await queue.perform { [self] () -> CameraMonitor.Outcome in
            guard !monitor.isPaused, camera.link.isPresent else { return .hung }  // moved on; the monitor has too
            let arrival = camera.link.arrival
            do {
                let mode = try await camera.identify()
                guard arrival == camera.link.arrival, camera.link.isPresent else { return .unclear }
                timeouts = 0
                switch mode {
                case .develop(let slots):
                    connected(camera, slots, failedToo: arrival != retriedArrival)
                    retriedArrival = arrival
                    importer.cameraReady()
                    return .ready
                case .cardReader:
                    letGo(.cardReader)
                    importer.cardReady(session: self)
                    return .otherMode
                case .other(let name):
                    letGo(.otherMode(name))
                    return .otherMode
                }
            } catch {
                guard camera.link.isPresent else { return .unclear }
                if case .timeout = error as? CameraError { timeouts += 1 } else { timeouts = 0 }
                if timeouts >= 3 || isWedge(error) { letGo(.notResponding); return .hung }
                letGo(.failed(describe(error)))
                return .unclear
            }
        }
        if connection != before || engine != nil { refreshPreview() }
        return outcome
    }

    private func cameraLeft() {
        timeouts = 0
        letGo(.noCamera)
        refreshPreview()
    }

    private func connected(_ e: any DevelopEngine, _ slots: [Look], failedToo: Bool) {
        engine = e
        cameraSlots = slots
        looks = [.sooc] + slots
        connection = .connected(kind: e.kind)
        cache = [:]
        cacheOrder = []
        // Kept photos still waiting for their final JPEG (the app was quit, or the camera was away).
        renderMissing(on: Self.allPhotos, failedToo: failedToo)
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
        guard !sender.isBusy, !slots.isBusy else { return }
        importer.prepare(index: store.importIndex(photos: photos), lastImportAt: store.lastImportAt, waitForCamera: preferredEngine == .camera)
    }

    /// Gives the camera to an import, after the render or check in progress.
    func releaseCamera() async {
        if preferredEngine == .camera { monitor.pause() }
        letGo(.importing)
        await queue.perform { [self] in
            if preferredEngine == .camera { await camera.disconnect() }
        }
    }

    /// The import is done with the camera.
    func takeCameraBack() {
        guard preferredEngine == .camera else { connectSimulator(); return }
        monitor.resume()
    }

    func focus(on p: Photo?) {
        guard let p else { return }
        recipeEditor.isShown = false
        day = p.dayName
        if !filter.shows(status(of: p)) { filter = .all }
        select(p.id)
    }

    // MARK: Look and settings (remembered per photo)

    var draft: Draft {
        get {
            guard let p = current, let e = entry(of: p) else { return Draft() }
            return Draft(adjustments: e.adjustments ?? Adjustments())
        }
        set { change(nil, newValue.adjustments) }
    }

    private func change(_ look: Look?, _ adjustments: Adjustments) {
        guard let p = current, status(of: p) != .sent else { return }
        lastDecision = nil
        wantsBefore = false
        store.update(p) { e in
            if let look {
                e.look = look.id
                e.lookName = look.source == .asShot ? nil : look.name
                e.recipe = look.recipe
                e.recipeExtras = look.extras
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
        guard let e = current.flatMap(entry(of:)), case let source = Look.source(of: e.look), source != .asShot else { return .sooc }
        return Look(source: source, name: e.lookName ?? e.look, recipe: e.recipe, extras: e.recipeExtras)
    }

    /// The looks to list: the camera's, or without a camera the photo's own, so you can always see what it's set to.
    var listedLooks: [Look] {
        guard case .slot = currentLook.source, !looks.contains(where: { $0.id == currentLook.id }) else { return looks }
        return looks + [currentLook]
    }

    /// My Recipes, and the photo's own when that one has been deleted since.
    var listedRecipes: [Look] {
        let mine = savedRecipes.map(\.look)
        guard case .saved = currentLook.source, !mine.contains(where: { $0.id == currentLook.id }) else { return mine }
        return mine + [currentLook]
    }

    /// The slot on the camera, or your saved recipe, holds something else now than when this photo got it. The photo
    /// keeps the one it has.
    var lookHasChanged: Bool {
        let mine = currentLook
        guard mine.source != .asShot, let now = (looks + savedRecipes.map(\.look)).first(where: { $0.id == mine.id }) else { return false }
        return now.recipe != mine.recipe || mine.extras != nil && now.extras != mine.extras
    }

    /// 0–7: as shot or a slot on the camera.
    func pick(slot: Int) { if let look = looks.first(where: { $0.slot == slot }) { pick(look) } }

    func pick(_ look: Look) {
        guard !isLocked else { return }
        guard look.source == .asShot || current.map(renderable) == true else {
            previewError = current.map { EngineError.noRAF($0.stem).errorDescription ?? "" }
            return
        }
        guard look.source == .asShot || look.recipe != nil else {
            previewError = "\(look.name) uses a setting Cassini can't read yet, so it can't be rendered faithfully."
            return
        }
        change(look, draft.adjustments)
    }

    // MARK: Copy settings to other photos

    /// Everything you set on the photo you copied from: the recipe itself, the changes and the exposure.
    struct CopiedSettings {
        var look: Look
        var adjustments: Adjustments
        var title: String { look.name + (adjustments.exposure == 0 ? "" : " " + EV.label(adjustments.exposure)) + (adjustments.hasOverrides ? " · edited" : "") }
    }
    private(set) var copied: CopiedSettings?

    /// C. Also from a photo that's already in Photos.
    func copySettings() {
        guard current != nil else { return }
        let c = CopiedSettings(look: currentLook, adjustments: draft.adjustments)
        copied = c
        flash(Toast(text: "Settings copied · \(c.title)", icon: "doc.on.doc", tint: .undecided))
    }

    var canPasteSettings: Bool { copied != nil && !isLocked && engine != nil && current.map(renderable) == true }

    /// V: this photo gets exactly the copied settings, in place of its own. The decision stays.
    func pasteSettings() {
        guard let copied else {
            flash(Toast(text: "Nothing copied yet · press C on a photo first", icon: "doc.on.doc", tint: .undecided))
            return
        }
        guard canPasteSettings else { return }
        change(copied.look, copied.adjustments)
    }

    /// Runs `body` with the camera, after the photo you're looking at and before final renders of kept photos. Only the
    /// newest request is kept. Not run without a camera.
    func whenCameraIsFree(_ body: @escaping @MainActor (any DevelopEngine) async throws -> Void) {
        queue.enqueue(.sample) { [weak self] in
            guard let self, let engine else { return }
            do { try await body(engine) } catch { cameraFailed(error) }
        }
    }

    // MARK: C1–C7 on the camera

    var canSaveToCamera: Bool { engineKind != nil && engine is any SlotEditor }

    /// Runs `body` with the camera to itself, after the render in progress.
    func withSlots<T: Sendable>(_ body: @escaping @Sendable (any SlotEditor) async throws -> T) async -> Result<T, any Error> {
        await queue.perform { [self] () -> Result<T, any Error> in
            guard let editor = engine as? any SlotEditor else {
                return .failure(CameraError.invalid("Connect the camera by USB in RAW CONV. mode first."))
            }
            do { return .success(try await body(editor)) } catch {
                let cause: any Error = (error as? SlotInterrupted)?.cause ?? error
                cameraFailed(cause)
                refreshPreview()
                return .failure(error)
            }
        }
    }

    /// A slot as just read from the camera. Photos keep the recipe they have.
    func slotRead(_ s: SlotSnapshot) {
        guard engine != nil, let i = cameraSlots.firstIndex(where: { $0.slot == s.slot }) else { return }
        cameraSlots[i] = Look(snapshot: s)
        looks = [.sooc] + cameraSlots
    }

    // MARK: My Recipes

    var savedRecipes: [SavedRecipe] { _ = reviewRevision; return store.recipes }

    func deleteRecipe(_ id: UUID) {
        store.deleteRecipe(id)
        reviewRevision += 1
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
        if before?.id != p.id { loadBefore(p) }  // ready by the time the render is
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
        if isRender, let p = current, before?.id != p.id { loadBefore(p) }
    }

    // MARK: Before and after

    var canCompare: Bool { previewIsRender && before != nil }
    /// The camera's version is on screen instead of yours.
    var showsBefore: Bool { canCompare && wantsBefore }
    var shownImage: NSImage? { showsBefore ? before?.image : preview }

    /// Space switches between before and after. Held down, it switches back on release.
    func compareKey(down: Bool, at time: TimeInterval) {
        if down {
            guard canCompare else { return }
            spaceDown = (time, showsBefore)
            wantsBefore = !showsBefore
        } else if let s = spaceDown {
            if time - s.at > 0.4 { wantsBefore = s.was }
            spaceDown = nil
        }
    }

    /// Decoded ahead of time, so switching is instant.
    private func loadBefore(_ p: Photo) {
        guard let data = originalData(p) else { return }
        Task { @MainActor [weak self] in
            let image = await Task.detached(priority: .userInitiated) { RAFPreview.decode(data) }.value
            guard let self, let image, currentID == p.id, before?.id != p.id else { return }
            before = (p.id, NSImage(cgImage: image, size: .zero))
        }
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
    func original(_ p: Photo) -> NSImage? { originalData(p).flatMap(NSImage.init(data:)) }

    private func originalData(_ p: Photo) -> Data? {
        let e = store.record(for: p)
        if e?.rendered == nil, let j = p.jpeg { return try? Data(contentsOf: j) }
        if let r = p.raf, let jpg = RAFPreview.jpeg(r) { return jpg }
        return e?.originalInTrash.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
    }

    // MARK: Decisions

    /// ⏎ Keep. With a look, the camera renders the full-size final JPEG in the background, in place of the camera's.
    func keep() {
        guard let p = current, !isLocked else { return }
        if !isSOOC && p.raf == nil && !renderable(p) { banner = "\(p.stem) has no RAF, so only As shot (0) can be kept."; return }
        let shown = shownPhotos
        decide(p, .kept)
        finishPhoto(p)
        let label = isSOOC ? "as shot" : currentLook.name + (draft.adjustments.exposure == 0 ? "" : " " + EV.label(draft.adjustments.exposure))
        let later = engine == nil && !isFinished(p) ? " · renders when the camera is connected" : ""
        flash(Toast(text: "\(p.stem) kept · \(label)\(later)", icon: "checkmark.circle.fill", tint: .kept))
        advance(from: p, in: shown)
    }

    /// X Reject: moved to the Trash when the day is sent to Photos (not before).
    func reject() {
        guard let p = current, !isLocked else { return }
        let shown = shownPhotos
        decide(p, .rejected)
        flash(Toast(text: "\(p.stem) rejected", icon: "xmark.circle.fill", tint: .rejected))
        advance(from: p, in: shown)
    }

    private func decide(_ p: Photo, _ status: ReviewStatus) {
        let before = store.record(for: p)
        let was = before?.status ?? .pending
        lastDecision = was == status ? nil : (p.id, was, before?.decidedAt)
        store.update(p) { e in
            e.status = status
            e.decidedAt = Stamp.now()
            if status == .kept { e.error = nil }
        }
        reviewRevision += 1
    }

    /// U: right after a decision, back to that photo as it was, also when the filter no longer shows it. Otherwise the photo
    /// you're looking at goes back to undecided.
    func undo() {
        guard let last = lastDecision, last.id != currentID, let p = photos.first(where: { $0.id == last.id }), status(of: p) != .sent else {
            undoDecision()
            return
        }
        lastDecision = nil
        store.update(p) { e in e.status = last.status; e.decidedAt = last.at }
        reviewRevision += 1
        if last.status == .kept { finishPhoto(p) }
        toast = nil
        go(to: p.id)
    }

    /// The photo you're looking at goes back to undecided. Look and settings stay.
    func undoDecision() {
        guard let p = current, !isLocked, status(of: p) != .pending else { return }
        let shown = shownPhotos
        lastDecision = nil
        store.update(p) { e in e.status = .pending; e.decidedAt = nil }
        reviewRevision += 1
        if filter.shows(.pending) { refreshPreview(); return }
        flash(Toast(text: "\(p.stem) moved to To Decide", icon: "circle", tint: .undecided))
        advance(from: p, in: shown)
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
        } catch where isDisconnect(error) {
            // Not this photo's fault: it's rendered when the camera is back.
            cameraFailed(error)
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

    /// Kept photos whose final JPEG is still to be made: queue them. Ones that failed only when `failedToo`.
    func renderMissing(on d: String, failedToo: Bool = true) {
        for p in photos(on: d) where store.status(of: p) == .kept && (failedToo || store.record(for: p)?.error == nil) { finishPhoto(p) }
    }

    private func cameraFailed(_ error: any Error) {
        if isWedge(error) {
            letGo(.notResponding)
            monitor.stop()
        } else if isDisconnect(error), preferredEngine == .camera {
            letGo(.checking)
            monitor.look()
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
        if case .saved = Look.source(of: e.look) { return (e.lookName ?? "Recipe") + evText }
        return e.look + evText
    }

    func revealLibrary() {
        let target = current?.folder ?? root ?? AppConfig.libraryRoot
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }
}

struct Toast: Equatable {
    enum Tint { case kept, rejected, undecided, sent }
    let text: String
    let icon: String
    let tint: Tint
}
