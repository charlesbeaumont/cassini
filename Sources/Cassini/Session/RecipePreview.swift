// Tries the recipe on the Recipes page on three of your photos, picked at random. Each change is rendered by the camera:
// first on the photo it already holds (about 1.5 s), then on the others (about 3.5 s each). Nothing is saved.
import AppKit
import FujiKit
import Foundation
import Observation

@MainActor
@Observable
final class RecipePreview {
    static let count = 3

    private(set) var photos: [Photo] = []
    /// What's on screen per photo, and the recipe it was made with (nil: as shot).
    private(set) var images: [String: NSImage] = [:]
    private var shows: [String: Finish] = [:]
    private(set) var problems: [String: String] = [:]
    /// The recipe to show. Nil while the panel is hidden or no readable recipe is chosen.
    private var wanted: Finish?

    @ObservationIgnored private var cache: [Key: NSImage] = [:]
    @ObservationIgnored private var cacheOrder: [Key] = []
    /// The photo rendered last, so most likely the one the camera still holds.
    @ObservationIgnored private var loaded: String?
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored var pause = Duration.milliseconds(250)

    private struct Key: Hashable { let photo: String, finish: Finish }

    @ObservationIgnored private unowned let session: DevelopSession
    init(_ session: DevelopSession) { self.session = session }

    /// What decides the pictures. The name doesn't, so typing one renders nothing.
    var recipe: Finish? {
        guard var r = session.recipeEditor.content else { return nil }
        r.name = ""
        return Finish(recipe: r.recipe, extras: r.extras)
    }

    func isRendering(_ p: Photo) -> Bool {
        session.engineKind != nil && wanted != nil && shows[p.id] != wanted && problems[p.id] == nil
    }
    /// The picture is the camera's own, not made with the recipe.
    func isAsShot(_ p: Photo) -> Bool { shows[p.id] == nil }

    // MARK: Steps

    /// The panel appeared, or something changed: the recipe, the camera, the photos.
    func refresh() {
        wanted = recipe
        problems = [:]
        fill()
        for p in photos { showBest(p) }
        debounce?.cancel()
        guard wanted != nil, session.engineKind != nil else { return }
        debounce = Task { [weak self, pause] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            self?.renderNext()
        }
    }

    func hide() {
        debounce?.cancel()
        wanted = nil
    }

    /// Three other photos.
    func shuffle() {
        let old = Set(photos.map(\.id))
        photos = []
        images = [:]
        shows = [:]
        fill(avoiding: old)
        refresh()
    }

    // MARK: Which photos

    /// Any photo the camera can render, except rejected ones.
    private var pool: [Photo] { session.photos.filter { session.renderable($0) && session.status(of: $0) != .rejected } }
    var canShuffle: Bool { pool.count > Self.count }

    /// Keeps the photos that are still there and adds random ones, from days that aren't shown yet if possible.
    private func fill(avoiding: Set<String> = []) {
        let pool = pool
        photos = photos.compactMap { p in pool.first { $0.id == p.id } }
        while photos.count < Self.count {
            let left = pool.filter { p in !photos.contains { $0.id == p.id } }
            let fresh = left.filter { !avoiding.contains($0.id) }
            let from = fresh.isEmpty ? left : fresh
            let days = Set(from.map(\.dayName)), newDays = days.subtracting(photos.map(\.dayName))
            guard let day = (newDays.isEmpty ? days : newDays).randomElement(), let p = from.filter({ $0.dayName == day }).randomElement() else { return }
            photos.append(p)
        }
    }

    // MARK: Pictures

    /// The finished picture if there is one. Without a camera, never one made with another recipe.
    private func showBest(_ p: Photo) {
        if let wanted, let img = cache[Key(photo: p.id, finish: wanted)] {
            show(img, wanted, p)
        } else if images[p.id] == nil || session.engineKind == nil && shows[p.id] != wanted || wanted == nil && shows[p.id] != nil {
            shows[p.id] = nil
            let jpeg = session.entry(of: p)?.rendered == nil ? p.jpeg : nil
            Task { [weak self] in
                let img = await Task.detached(priority: .userInitiated) {
                    (jpeg.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) } ?? p.raf.flatMap(RAFPreview.jpeg)).flatMap(Self.small)
                }.value
                // A render may have been quicker.
                guard let self else { return }
                if shows[p.id] == nil, photos.contains(where: { $0.id == p.id }) { images[p.id] = img.map(Self.image) }
            }
        }
    }

    private func show(_ img: NSImage, _ f: Finish, _ p: Photo) {
        images[p.id] = img
        shows[p.id] = f
    }

    /// One photo at a time, so a change in between is picked up right away.
    private func renderNext() {
        session.whenCameraIsFree { [weak self, session] engine in
            // The session owns this object, so it has to stay until the render is done.
            defer { withExtendedLifetime(session) {} }
            guard let self, let wanted else { return }
            let todo = photos.filter(isRendering)
            guard let p = todo.first(where: { $0.id == self.loaded }) ?? todo.first else { return }
            loaded = p.id
            do {
                let data = try await engine.render(p, settings: wanted.renderSettings, full: false)
                guard let cg = await Task.detached(priority: .userInitiated, operation: { Self.small(data) }).value else { throw EngineError.unreadable(p.stem) }
                let img = Self.image(cg)
                remember(img, Key(photo: p.id, finish: wanted))
                if self.wanted == wanted, photos.contains(where: { $0.id == p.id }) { show(img, wanted, p) }
            } catch {
                // A camera that left isn't the photo's fault; it's rendered when the camera is back.
                if !isDisconnect(error), self.wanted == wanted { problems[p.id] = describe(error) }
                loaded = nil
                if !isDisconnect(error), !isWedge(error) { renderNext() }
                throw error
            }
            renderNext()
        }
    }

    private func remember(_ img: NSImage, _ k: Key) {
        if cache.updateValue(img, forKey: k) == nil { cacheOrder.append(k) }
        if cacheOrder.count > 24 { cache[cacheOrder.removeFirst()] = nil }
    }

    /// Large enough for the widest panel on a Retina screen, small enough to keep a couple of dozen.
    private nonisolated static func small(_ d: Data) -> CGImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1280,
                                                          kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
    }
    private static func image(_ cg: CGImage) -> NSImage { NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)) }
}
