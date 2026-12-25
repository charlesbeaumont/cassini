import AppKit
import CoreGraphics
import FujiKit
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Cassini

/// A throwaway library folder. Its records and its Trash live inside it (AppConfig), so nothing touches the real ones.
@MainActor
final class Library {
    let root: URL
    /// All of them in one folder, emptied when the next run starts (a session may still use one when its test ends).
    private static let parent: URL = {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("cassini-tests", isDirectory: true)
        try? FileManager.default.removeItem(at: u)
        return u
    }()
    init() throws {
        root = Self.parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    var support: URL { root.appendingPathComponent(".cassini") }
    func url(_ path: String) -> URL { root.appendingPathComponent(path) }
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url(path).path) }
    func data(_ path: String) throws -> Data { try Data(contentsOf: url(path)) }

    func write(_ path: String, _ data: Data) throws {
        try FileManager.default.createDirectory(at: url(path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url(path))
    }

    /// A RAW+JPEG shot (the RAF is a stand-in: the engine here never opens it).
    func shoot(_ day: String, _ stem: String) throws {
        try write("\(day)/\(stem).RAF", Data("raf \(stem)".utf8))
        try write("\(day)/\(stem).JPG", Pixel.jpeg(200))
    }

    func trashed() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: support.appendingPathComponent("Trash").path)) ?? []).map { String($0.dropFirst(9)) }.sorted()
    }

    func session(_ engine: FakeEngine? = nil) -> DevelopSession {
        let s = DevelopSession()
        s.engineOverride = .simulator
        if let engine { s.makeSimulator = { engine } }
        s.open(root)
        return s
    }
}

enum Pixel {
    /// A small gray JPEG.
    static func jpeg(_ gray: UInt8) -> Data {
        let ctx = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: CGFloat(gray) / 255, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return out as Data
    }
}

/// Stands in for the camera: seven looks, renders on demand, and notices commands that overlap.
actor FakeEngine: DevelopEngine {
    nonisolated let kind = "fake"
    var recipes: [Recipe?]
    private(set) var full: [RenderSettings] = []
    private(set) var overlapped = false
    private var busy = false
    var delay: Duration
    var failure: (any Error)?

    init(delay: Duration = .milliseconds(5), recipes: [Recipe?] = SimulatedEngine.slots) { self.delay = delay; self.recipes = recipes }
    func set(delay: Duration) { self.delay = delay }
    func set(recipe: Recipe, slot: Int) { recipes[slot - 1] = recipe }
    func fail(_ e: (any Error)?) { failure = e }

    private func command() async {
        if busy { overlapped = true }
        busy = true
        try? await Task.sleep(for: delay)
        busy = false
    }
    func connect() async throws -> [Look] {
        await command()
        return recipes.enumerated().map { Look(slot: $0.offset + 1, name: $0.element?.name ?? "?", recipe: $0.element) }
    }
    func render(_ photo: Photo, settings: RenderSettings, full isFull: Bool) async throws -> Data {
        await command()
        if let failure { throw failure }
        if isFull { full.append(settings) }
        return Pixel.jpeg(isFull ? UInt8(full.count) : 90)
    }
    func disconnect() async { await command() }
}

/// Stands in for the camera's card.
final class FakeCard: PhotoSource, @unchecked Sendable {
    let route = ImportRoute.usb
    var items: [ImportItem]
    /// Names whose download fails; the link is lost at `breakAt`.
    var bad: Set<String> = []
    var breakAt: String?
    private(set) var fetched: [String] = []

    init(_ items: [ImportItem]) { self.items = items }

    static func shot(_ stem: String, _ time: String, raw: Bool = true, jpeg: Bool = true) -> [ImportItem] {
        ((raw ? ["RAF"] : []) + (jpeg ? ["JPG"] : [])).map {
            ImportItem(id: "ptp:\(stem).\($0).\(time)", name: "\(stem).\($0)", size: FakeCard.bytes("\(stem).\($0)").count, captured: CaptureTime.parseISO(time))
        }
    }
    static func bytes(_ name: String) -> Data { name.hasSuffix("JPG") ? Pixel.jpeg(120) : Data("raf \(name)".utf8) }

    func list(hint: ListHint) async throws -> [ImportItem] { items }
    func thumbnail(for item: ImportItem) async throws -> Data? { nil }
    func read(_ item: ImportItem, offset: Int, length: Int) async throws -> Data? { nil }
    func download(_ item: ImportItem, to destination: URL, progress: @escaping @Sendable (Int, Int?) -> Void) async throws -> Int {
        if item.name == breakAt { throw ImportError.link("unplugged") }
        if bad.contains(item.name) { throw ImportError.invalid("bad file") }
        fetched.append(item.name)
        let d = Self.bytes(item.name)
        try d.write(to: destination)
        return d.count
    }
    func close() async {}
}

/// Waits for `condition`, failing the test after five seconds.
@MainActor
func until(_ what: String, _ condition: () async -> Bool) async {
    let end = ContinuousClock.now + .seconds(5)
    while ContinuousClock.now < end {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("never happened: \(what)")
}

@MainActor
func connect(_ s: DevelopSession) async {
    s.connect()
    await until("connected") { s.engineKind != nil }
}
