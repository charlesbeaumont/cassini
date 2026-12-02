// The develop loop: walk the photos one by one, pick a look + exposure, approve / keep JPEG / reject, next.
import AppKit
import FujiKit
import Foundation
import Observation

enum EngineChoice: String, CaseIterable, Identifiable {
    case camera = "Camera (USB)"
    case simulator = "Simulator"
    var id: String { rawValue }
}

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected(kind: String)
    case failed(String)
}

/// Your in-progress choice for one photo (not saved until you decide).
struct Draft: Hashable {
    var slot: Int = 0
    var adjustments = Adjustments()
}

@MainActor
@Observable
final class DevelopSession {
    static let shared = DevelopSession()
    /// UI: inspector "More settings" expanded.
    var showMore = false
    // Library
    private(set) var root: URL?
    private(set) var photos: [Photo] = []
    var currentID: String?
    /// Sidebar selection: which photos the filmstrip shows (and where ↑↓ move).
    var filter: PhotoFilter = .all { didSet { filterChanged() } }

    // Camera
    private(set) var connection: ConnectionState = .disconnected
    private(set) var looks: [Look] = [.sooc]
    private var engine: (any DevelopEngine)?
    var engineKind: String? { if case .connected(let k) = connection { k } else { nil } }

    // Current photo's look
    private var drafts: [String: Draft] = [:]
    /// The last look you used sticks to the next photo (exposure and overrides reset).
    private var stickySlot = 0
    private(set) var preview: NSImage?
    private(set) var previewIsRender = false
    private(set) var isRendering = false
    private(set) var previewError: String?
    var comparing = false

    // Status
    private(set) var banner: String?
    /// Brief confirmation after a decision (the app has already moved on, so you need to see what happened).
    private(set) var toast: Toast?
    private var toastTask: Task<Void, Never>?
    /// The "all decided" summary over the preview.
    var showSummary = false
    private(set) var fullPending = 0
    /// Bumped whenever a review decision changes, so views re-read the store.
    private(set) var reviewRevision = 0

    let reviews = ReviewStore()
    private let queue = JobQueue()
    private var cache: [String: NSImage] = [:]
    private var cacheOrder: [String] = []
    private var debounce: Task<Void, Never>?

    init() {
        queue.onChange = { [weak self] in self?.fullPending = self?.queue.fullPending ?? 0 }
    }

    // MARK: Library

    func open(_ folder: URL) {
        root = folder
        photos = PhotoScanner.scan(folder)
        drafts = [:]
        cache = [:]
        cacheOrder = []
        reviewRevision += 1
        // Start where there's work to do: the first pending photo that can be developed (has a RAF), else any pending.
        let pending = photos.filter { reviews.status(of: $0) == .pending }
        currentID = (pending.first { $0.raf != nil } ?? pending.first ?? photos.first)?.id
        if !SelfTest.isActive { UserDefaults.standard.set(folder.path, forKey: "libraryRoot") }
        refreshPreview()
    }

    func rescan() { if let root { let keep = currentID; open(root); if let keep, photos.contains(where: { $0.id == keep }) { currentID = keep; refreshPreview() } } }

    var visiblePhotos: [Photo] {
        _ = reviewRevision
        return photos.filter { p in
            switch filter {
            case .all: true
            case .status(let s): reviews.status(of: p) == s
            case .day(let d): p.folder.lastPathComponent == d
            }
        }
    }

    /// Day folders in the library, newest first (ImportLibrary's YYYY-MM-DD layout).
    var days: [String] {
        Array(Set(photos.map { $0.folder.lastPathComponent })).sorted(by: >)
    }

    func count(_ f: PhotoFilter) -> Int {
        _ = reviewRevision
        switch f {
        case .all: return photos.count
        case .status(let s): return photos.filter { reviews.status(of: $0) == s }.count
        case .day(let d): return photos.filter { $0.folder.lastPathComponent == d && reviews.status(of: $0) == .pending }.count
        }
    }

    /// Picking a list in the sidebar jumps to its first photo when the current one isn't in it.
    private func filterChanged() {
        let list = visiblePhotos
        if !list.contains(where: { $0.id == currentID }), let first = list.first { select(first.id) }
    }

    var current: Photo? { photos.first { $0.id == currentID } }
    var currentIndex: Int? { photos.firstIndex { $0.id == currentID } }
    var pendingCount: Int { _ = reviewRevision; return photos.filter { reviews.status(of: $0) == .pending }.count }

    func status(of p: Photo) -> ReviewStatus { _ = reviewRevision; return reviews.status(of: p) }
    func entry(of p: Photo) -> ReviewEntry? { _ = reviewRevision; return reviews.entry(for: p) }

    func select(_ id: String) {
        guard id != currentID else { return }
        currentID = id
        comparing = false
        refreshPreview()
    }

    func step(_ delta: Int) {
        let list = visiblePhotos
        guard let i = list.firstIndex(where: { $0.id == currentID }) else { if let f = list.first { select(f.id) }; return }
        let j = min(max(i + delta, 0), list.count - 1)
        select(list[j].id)
    }

    /// Next photo still pending after the current one (wrapping), or stay if none.
    func advance() {
        guard let i = currentIndex else { return }
        let order = Array(photos[(i + 1)...]) + Array(photos[..<i])
        if let next = order.first(where: { reviews.status(of: $0) == .pending }) {
            select(next.id)
        } else {
            showSummary = true
            refreshPreview()
        }
    }

    // MARK: Camera

    func connect(_ choice: EngineChoice) {
        let old = engine
        engine = nil
        looks = [.sooc]
        connection = .connecting
        cache = [:]
        cacheOrder = []
        Task { @MainActor in
            await old?.disconnect()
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

    // MARK: Import (USB CARD READER) → develop (USB RAW CONV.)

    let importer = ImportController()
    /// One camera connection for the app's lifetime: it survives the camera leaving and coming back (mode switches),
    /// so retries never pile up extra device browsers competing for the camera.
    private var cameraEngineStore: CameraEngine?
    var cameraEngine: CameraEngine {
        if let e = cameraEngineStore { return e }
        let e = CameraEngine()
        cameraEngineStore = e
        return e
    }
    /// Set by the self-test so it never reads or writes your saved preference.
    var engineOverride: EngineChoice?
    var preferredEngine: EngineChoice {
        engineOverride ?? EngineChoice(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .simulator
    }

    /// ⌘I / sidebar: copy new photos off the camera into the library.
    func startImport() {
        importer.start(into: ImportController.libraryRoot(for: root), session: self, waitForCamera: preferredEngine == .camera)
    }

    /// Let go of the camera so another USB session (the card reader import) can open it.
    func releaseCamera() async {
        guard let e = engine, e.kind == "camera" else { return }
        engine = nil
        looks = [.sooc]
        connection = .disconnected
        await e.disconnect()
    }

    /// One attempt to open the develop connection; true when the camera answered in RAW CONV. mode.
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

    /// After an import that doesn't wait for the camera: back to whatever engine was in use.
    func reconnectAfterImport(selecting stem: String?) {
        if engine == nil { connect(preferredEngine) }
        focusOnImported(stem)
    }

    /// Show the To Do list, starting at the first newly imported photo.
    func focusOnImported(_ stem: String?) {
        filter = .status(.pending)
        if let stem, let p = photos.first(where: { $0.stem == stem }) { select(p.id) }
    }

    // MARK: Look editing

    var draft: Draft {
        get { currentID.flatMap { drafts[$0] } ?? defaultDraft() }
        set { if let id = currentID { drafts[id] = newValue; refreshPreview() } }
    }

    private func defaultDraft() -> Draft {
        guard let p = current else { return Draft() }
        if let e = reviews.entry(for: p), e.status == .approved, let look = e.look,
           let slot = looks.first(where: { $0.label == look })?.slot {
            return Draft(slot: slot, adjustments: e.adjustments ?? Adjustments())
        }
        return Draft(slot: renderable(p) && looks.contains { $0.slot == stickySlot } ? stickySlot : 0)
    }

    /// The real camera needs the RAF; the simulator can work from the JPEG.
    func renderable(_ p: Photo) -> Bool { engine is SimulatedEngine ? (p.jpeg != nil || p.raf != nil) : p.raf != nil }

    var currentLook: Look { looks.first { $0.slot == draft.slot } ?? .sooc }

    func pick(slot: Int) {
        guard looks.contains(where: { $0.slot == slot }) else { return }
        guard slot == 0 || current.map(renderable) == true else { previewError = current.map { EngineError.noRAF($0.stem).errorDescription ?? "" }; return }
        var d = draft
        d.slot = slot
        stickySlot = slot
        draft = d
    }

    func nudgeExposure(_ steps: Int) {
        guard current.map(renderable) == true, engine != nil else { return }
        var d = draft
        d.adjustments.nudgeExposure(steps)
        draft = d
    }

    func resetAdjustments() {
        var d = draft
        d.adjustments = Adjustments()
        draft = d
    }

    /// True when what you see is just the camera JPEG (no render needed).
    var isSOOC: Bool { draft.slot == 0 && draft.adjustments.isNeutral }

    // MARK: Preview

    private func cacheKey(_ p: Photo, _ d: Draft) -> String { "\(p.id)|\(d.slot)|\(d.adjustments.hashValue)|\(engineKind ?? "")" }

    func refreshPreview() {
        debounce?.cancel()
        previewError = nil
        guard let p = current else { preview = nil; return }
        let d = draft
        if d.slot == 0 && d.adjustments.isNeutral || engine == nil || !renderable(p) {
            preview = Self.loadJPEG(p)
            previewIsRender = false
            isRendering = false
            if preview == nil && p.jpeg == nil { previewError = "No JPEG for \(p.stem); pick a look to render the RAF." }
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
            if currentID == p.id, cacheKey(p, draft) == key {
                previewError = describe(error)
                isRendering = false
            }
            if isWedge(error) { wedged(error) }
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

    /// ⏎: approve what's on screen. The camera JPEG as-is is "keep"; anything else is rendered full-size in the background.
    func approve() {
        guard let p = current else { return }
        if isSOOC { keepJPEG(); return }
        guard let engine else { banner = "Connect the camera to render this look, or press A to keep the camera JPEG."; return }
        let d = draft
        let look = currentLook
        let fileName = "\(p.stem)__\(look.label)\(d.adjustments.exposure == 0 ? "" : EV.short(d.adjustments.exposure)).jpg"
        reviews.set(ReviewEntry(stem: p.stem, status: .approved, look: look.label, lookName: look.recipe?.name ?? look.name,
                                recipe: look.recipe, adjustments: d.adjustments, output: nil, error: nil,
                                decidedAt: ReviewStore.now(), engine: engine.kind), for: p)
        reviewRevision += 1
        let settings = look.renderSettings(d.adjustments)
        flash(Toast(text: "\(p.stem) approved · \(look.label)\(d.adjustments.exposure == 0 ? "" : " " + EV.label(d.adjustments.exposure))",
                    icon: StatusIcon.approved, tint: .approved))
        queue.enqueue(.full) { [weak self] in await self?.renderFull(p, settings, fileName, engine) }
        advance()
    }

    private func renderFull(_ p: Photo, _ settings: RenderSettings, _ fileName: String, _ engine: any DevelopEngine) async {
        do {
            let data = try await engine.render(p, settings: settings, full: true)
            try FileManager.default.createDirectory(at: p.developedFolder, withIntermediateDirectories: true)
            let url = p.developedFolder.appendingPathComponent(fileName)
            try data.write(to: url, options: .atomic)
            reviews.update(p) { $0.output = "developed/\(fileName)"; $0.error = nil }
        } catch {
            reviews.update(p) { $0.error = describe(error) }
            banner = "\(p.stem): full render failed — \(describe(error))"
            if isWedge(error) { wedged(error) }
        }
        reviewRevision += 1
    }

    /// A: keep the camera JPEG unchanged (copied into developed/ so that folder is your whole keeper set).
    func keepJPEG() {
        guard let p = current else { return }
        guard let jpeg = p.jpeg else { banner = "\(p.stem) has no camera JPEG; pick a look and press ⏎ to render one."; return }
        var output: String?
        var err: String?
        do {
            try FileManager.default.createDirectory(at: p.developedFolder, withIntermediateDirectories: true)
            let dest = p.developedFolder.appendingPathComponent(jpeg.lastPathComponent)
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.copyItem(at: jpeg, to: dest)
            output = "developed/\(jpeg.lastPathComponent)"
        } catch { err = describe(error) }
        reviews.set(ReviewEntry(stem: p.stem, status: .keptJPEG, look: "SOOC", lookName: nil, recipe: nil, adjustments: nil,
                                output: output, error: err, decidedAt: ReviewStore.now(), engine: nil), for: p)
        reviewRevision += 1
        flash(Toast(text: "\(p.stem) · kept camera JPEG", icon: StatusIcon.kept, tint: .kept))
        advance()
    }

    /// X: not a keeper. Nothing is deleted.
    func reject() {
        guard let p = current else { return }
        reviews.set(ReviewEntry(stem: p.stem, status: .rejected, decidedAt: ReviewStore.now()), for: p)
        reviewRevision += 1
        flash(Toast(text: "\(p.stem) rejected", icon: StatusIcon.rejected, tint: .rejected))
        advance()
    }

    /// U: back to pending. A file already written to developed/ is left there.
    func undoDecision() {
        guard let p = current else { return }
        showSummary = false
        reviews.clear(p)
        reviewRevision += 1
        refreshPreview()
    }

    private func wedged(_ error: any Error) {
        connection = .failed("The camera stopped answering. Switch it OFF, wait 3 s, switch it ON, then reconnect.")
        engine = nil
    }

    func dismissBanner() { banner = nil }

    private func flash(_ t: Toast) {
        toast = t
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    // MARK: Progress

    struct Tally { var approved = 0, kept = 0, rejected = 0, pending = 0; var decided: Int { approved + kept + rejected } }

    var tally: Tally {
        _ = reviewRevision
        var t = Tally()
        for p in photos {
            switch reviews.status(of: p) {
            case .approved: t.approved += 1
            case .keptJPEG: t.kept += 1
            case .rejected: t.rejected += 1
            case .pending: t.pending += 1
            }
        }
        return t
    }

    /// Opens the developed/ folder of the current day (or the library root) in Finder.
    func revealDeveloped() {
        guard let p = current ?? photos.first else { return }
        let dev = p.developedFolder
        let target = FileManager.default.fileExists(atPath: dev.path) ? dev : p.folder
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }

    /// The short label for a decided photo: "C3 +⅔", "JPEG", "✕".
    func decisionLabel(_ p: Photo) -> String? {
        guard let e = entry(of: p) else { return nil }
        switch e.status {
        case .pending: return nil
        case .approved:
            let ev = e.adjustments?.exposure ?? 0
            return (e.look ?? "") + (ev == 0 ? "" : " " + EV.label(ev).replacingOccurrences(of: " EV", with: ""))
        case .keptJPEG: return "JPEG"
        case .rejected: return nil
        }
    }
    func show(_ message: String) { banner = message }
}

struct Toast: Equatable {
    enum Tint { case approved, kept, rejected }
    let text: String
    let icon: String
    let tint: Tint
}

enum StatusIcon {
    static let approved = "checkmark.circle.fill"
    static let kept = "checkmark.circle"
    static let rejected = "xmark.circle.fill"
}

enum PhotoFilter: Hashable {
    case all
    case status(ReviewStatus)
    case day(String)
}
