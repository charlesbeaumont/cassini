// Phase 1 of a session: copy new photos off the camera over USB (CONNECTION MODE › USB CARD READER), then wait for
// the camera to come back in USB RAW CONV. mode and process. You choose the scope first (since the last import, since a
// moment you pick, or everything new). The card is only read (FujiKit wraps imports in ReadOnlyPTP), and a photo that is
// already in the library is never downloaded again (ImportIndex), so nothing you've edited is ever overwritten.
//
// Files come newest first. So "since the last import" starts at the last import that finished completely: one that was
// cut short is simply continued by the next.
import FujiKit
import Foundation
import Observation

@MainActor
@Observable
final class ImportController {
    enum Phase: Equatable {
        case idle
        /// Asking what to import: since the last import, since a chosen moment, or everything new.
        case choosing
        case connecting
        case listing
        case downloading(ImportProgress)
        /// Import finished; now waiting for the camera to reappear in RAW CONV. mode (camera engine only).
        case waitingForDevelopMode(ImportResult)
        case finished(ImportResult)
        case failed(String)
    }

    enum Scope: Hashable { case sinceLast, since, everything }

    private(set) var phase: Phase = .idle
    private var task: Task<Void, Never>?
    /// What the library already holds (refreshed each time the import card opens).
    private(set) var index = ImportIndex()
    private(set) var lastImportAt: Date?
    var scope: Scope = .sinceLast
    /// The moment picked for `.since`.
    var customDate = Date()
    private var waitForCamera = false
    var isBusy: Bool {
        switch phase {
        case .connecting, .listing, .downloading: true
        default: false
        }
    }
    var isVisible: Bool { phase != .idle }

    /// Step 1: show the choices, defaulting to "since the last import" when there was one.
    func prepare(index: ImportIndex, lastImportAt: Date?, waitForCamera: Bool) {
        guard !isBusy else { return }
        task?.cancel()
        self.index = index
        self.lastImportAt = lastImportAt
        scope = index.completeThrough == nil ? .everything : .sinceLast
        customDate = index.completeThrough?.date ?? Calendar.current.startOfDay(for: Date())
        self.waitForCamera = waitForCamera
        phase = .choosing
    }

    /// The cutoff for the chosen scope: only photos taken after it are imported.
    var cutoff: CaptureTime? {
        switch scope {
        case .sinceLast: index.completeThrough
        case .since: CaptureTime(date: customDate)
        case .everything: nil
        }
    }

    /// Step 2: import with the chosen scope.
    func confirm(session: DevelopSession) {
        guard case .choosing = phase else { return }
        start(session: session, after: cutoff)
    }

    /// After an import: also get the older photos it left on the card.
    func importOlder(session: DevelopSession) { start(session: session, after: nil) }

    /// After an import that was cut short: get the rest.
    func resume(session: DevelopSession) { start(session: session, after: cutoff) }

    private func start(session: DevelopSession, after: CaptureTime?) {
        guard !isBusy, let root = session.root else { return }
        let waiting = task
        waiting?.cancel()
        phase = .connecting
        task = Task { @MainActor [self] in
            await waiting?.value  // it may be trying the camera right now
            // The develop connection holds the camera; let go so the card-reader session can open.
            await session.releaseCamera()
            let transport = session.cameraEngine.transport
            do {
                try await transport.open(timeout: .seconds(20))
                phase = .listing
                // Raw PTP over the shared connection (fuji import-usb --ptp): read-only by construction (ReadOnlyPTP).
                let result = try await run(PTPCardSource(transport: transport, layout: .standard, route: .usb), session: session, after: after)
                await transport.close()
                guard let result else {
                    phase = .failed("The camera shows no photos. It's probably in USB RAW CONV. mode: switch CONNECTION MODE to USB CARD READER and try again.")
                    session.connect()
                    return
                }
                if waitForCamera, result.isComplete, result.photos > 0 {
                    phase = .waitingForDevelopMode(result)
                    await waitForDevelopMode(session, result)
                } else {
                    phase = .finished(result)
                    session.connect()
                }
            } catch {
                await transport.close()
                session.open(root)  // whatever did arrive
                phase = .failed(describe(error))
                session.connect()
            }
        }
    }

    /// One import from `card` into the session's library. Nil when the card shows no photos at all.
    func run(_ card: any PhotoSource, session: DevelopSession, after: CaptureTime?) async throws -> ImportResult? {
        guard let root = session.root else { return nil }
        // Offers only what the library doesn't have, so nothing else is even asked for.
        let source = GuardedSource(card, index: session.store.importIndex(photos: session.photos), after: after)
        let options = ImportOptions(since: after?.dayKey, thumbnails: false, includeRAW: true, includeMovies: false, includeUndated: true)
        let summary: ImportSummary
        do {
            summary = try await PhotoImporter.run(source: source, library: ImportLibrary(root: root), options: options) { event in
                Task { @MainActor [weak self] in self?.handle(event, source) }
            }
        } catch {
            await source.close()
            throw error
        }
        await source.close()
        guard !source.card.isEmpty else { return nil }

        let result = ImportResult(summary, source)
        session.open(root)
        session.store.importFinished(complete: result.isComplete, newest: source.card.newest, card: source.card)
        // Start on the first new photo that can be developed (has a RAF); else the first new photo.
        let new = Set(summary.saved.map { ($0.file as NSString).deletingPathExtension })
        let arrived = session.photos.filter { new.contains($0.stem) && session.status(of: $0) == .pending }
        session.focus(on: arrived.first { $0.raf != nil } ?? arrived.first)
        return result
    }

    /// Tries the develop connection every few seconds until the camera answers in RAW CONV. mode (or 5 minutes pass).
    private func waitForDevelopMode(_ session: DevelopSession, _ result: ImportResult) async {
        let deadline = ContinuousClock.now + .seconds(300)
        while ContinuousClock.now < deadline, !Task.isCancelled {
            if await session.tryConnectCamera() {
                phase = .idle
                return
            }
            try? await Task.sleep(for: .seconds(1))
        }
        if !Task.isCancelled { phase = .finished(result) }
    }

    func dismiss() {
        if case .waitingForDevelopMode = phase { task?.cancel() }
        if !isBusy { phase = .idle }
    }

    private func handle(_ e: ImportEvent, _ source: GuardedSource) {
        switch e {
        case .downloading(let item, _, _):
            if case .downloading(var p) = phase { p.next(item); phase = .downloading(p); return }
            guard isBusy else { return }
            var p = ImportProgress(source.offered)
            p.next(item)
            phase = .downloading(p)
        case .progress(_, let bytes, _):
            if case .downloading(var p) = phase { p.current = bytes; phase = .downloading(p) }
        default:
            break
        }
    }
}

/// Where a running import is, in photos (a RAW+JPEG shot is one) and bytes.
struct ImportProgress: Equatable, Sendable {
    let photos: Int
    let totalBytes: Int
    private(set) var name = ""
    private var seen = Set<String>()
    private var done = 0
    private var size = 0
    /// Bytes of the file arriving now.
    var current = 0
    private let started = Date()

    init(_ items: [ImportItem]) {
        photos = Set(items.map(GuardedSource.shot)).count
        totalBytes = items.reduce(0) { $0 + ($1.size ?? 0) }
    }

    mutating func next(_ item: ImportItem) {
        done += size
        size = item.size ?? 0
        current = 0
        name = item.name
        seen.insert(GuardedSource.shot(item))
    }

    var photo: Int { min(seen.count, photos) }
    var fraction: Double { totalBytes > 0 ? min(Double(done + current) / Double(totalBytes), 1) : 0 }

    /// "about 3 min left", once there's enough to go by.
    func timeLeft(now: Date = Date()) -> String? {
        let elapsed = now.timeIntervalSince(started)
        guard elapsed > 5, fraction > 0.02 else { return nil }
        let left = elapsed / fraction - elapsed
        return left < 60 ? "less than a minute left" : "about \(Int((left / 60).rounded())) min left"
    }
}

/// How an import ended, in photos.
struct ImportResult: Equatable, Sendable {
    var photos: Int
    /// Wanted, but not (completely) here.
    var missing: Int
    var known: Int
    /// On the card, not in the library, and older than where this import started.
    var older: Int
    var failures: [String]
    var interrupted: Bool

    var isComplete: Bool { !interrupted && failures.isEmpty }

    init(_ s: ImportSummary, _ source: GuardedSource) {
        let saved = Set(s.saved.map { $0.originalName.uppercased() })
        let notHere = source.offered.filter { !saved.contains($0.name.uppercased()) }
        let failed = Set(s.failures.map(\.name))
        // Files the importer found it already had aren't missing.
        let missingShots = Set(notHere.filter { s.interrupted || failed.contains($0.name) }.map(GuardedSource.shot))
        photos = Set(source.offered.filter { saved.contains($0.name.uppercased()) }.map(GuardedSource.shot)).subtracting(missingShots).count
        missing = missingShots.count
        known = source.knownPhotos
        older = source.olderPhotos
        failures = s.interrupted ? [] : s.failures.map(\.name)
        interrupted = s.interrupted
    }

    static func count(_ n: Int) -> String { "\(n) photo\(n == 1 ? "" : "s")" }

    var title: String {
        if interrupted { return "Import stopped early" }
        if !failures.isEmpty { return "Some photos didn't arrive" }
        return photos == 0 ? "Nothing new on the card" : "\(Self.count(photos)) imported"
    }

    var detail: String {
        var lines: [String] = []
        if interrupted {
            lines.append("\(photos) of \(Self.count(photos + missing)) arrived before the camera went away. Reconnect it and continue; the rest will follow.")
        } else if !failures.isEmpty {
            lines.append("\(Self.count(photos)) imported. Didn't arrive: \(failures.prefix(6).joined(separator: ", "))\(failures.count > 6 ? " and \(failures.count - 6) more" : "").")
        }
        if known > 0, photos == 0, isComplete { lines.append("\(Self.count(known)) already in your library.") }
        if older > 0 { lines.append("\(Self.count(older)) from before the last import \(older == 1 ? "isn't" : "aren't") in Cassini.") }
        return lines.joined(separator: "\n")
    }
}
