// Phase 1 of a session: copy new photos off the camera over USB (CONNECTION MODE › USB CARD READER), then wait for
// the camera to come back in USB RAW CONV. mode and develop. The card is only read (FujiKit wraps imports in
// ReadOnlyPTP), and the import record (manifest.json per day) means a photo is never copied twice.
import FujiKit
import Foundation
import Observation

@MainActor
@Observable
final class ImportController {
    enum Phase: Equatable {
        case idle
        case connecting
        case listing
        case downloading(index: Int, of: Int, name: String, fraction: Double)
        /// Import finished; now waiting for the camera to reappear in RAW CONV. mode (camera engine only).
        case waitingForDevelopMode(imported: Int)
        case finished(String)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private var task: Task<Void, Never>?
    var isBusy: Bool {
        switch phase {
        case .connecting, .listing, .downloading: true
        default: false
        }
    }
    var isVisible: Bool { phase != .idle }

    /// Where imports land: the open library root, or the parent of an open day folder, else ~/Pictures/Dial In.
    static func libraryRoot(for opened: URL?) -> URL {
        guard let opened else { return ImportLibrary.defaultRoot }
        return DayFormat.isDay(opened.lastPathComponent) ? opened.deletingLastPathComponent() : opened
    }

    func start(into root: URL, session: DevelopSession, waitForCamera: Bool) {
        guard !isBusy else { return }
        phase = .connecting
        task = Task { @MainActor in
            // The develop connection holds the camera; let go so the card-reader session can open.
            await session.releaseCamera()
            let transport = session.cameraEngine.transport
            let library = ImportLibrary(root: root)
            do {
                try await transport.open(timeout: .seconds(20))
                phase = .listing
                // Raw PTP over the shared connection (fuji import-usb --ptp): read-only by construction (ReadOnlyPTP).
                let card = PTPCardSource(transport: transport, layout: .standard, route: .usb)
                let options = ImportOptions(since: nil, thumbnails: false, includeRAW: true, includeMovies: false, includeUndated: true)
                let summary: ImportSummary
                do {
                    summary = try await PhotoImporter.run(source: card, library: library, options: options) { [weak self] event in
                        Task { @MainActor in self?.handle(event) }
                    }
                } catch {
                    await card.close()
                    throw error
                }
                await card.close()
                await transport.close()
                if summary.plan.listed == 0 {
                    phase = .failed("The camera shows no photos. It's probably in USB RAW CONV. mode: switch CONNECTION MODE to USB CARD READER and try again.")
                    session.reconnectAfterImport(selecting: nil)
                    return
                }
                var text = summary.saved.isEmpty ? "Nothing new on the card." : "\(summary.saved.count) file\(summary.saved.count == 1 ? "" : "s") imported."
                if !summary.failures.isEmpty { text += " \(summary.failures.count) failed: \(summary.failures.map(\.name).joined(separator: ", "))." }
                if summary.interrupted { text += " The camera went away before the end; import again to finish." }
                session.open(root)
                // Start on the first new photo that can be developed (has a RAF); else the first new photo.
                let stems = summary.saved.map { ($0.file as NSString).deletingPathExtension }
                let withRAF = Set(summary.saved.filter { $0.file.lowercased().hasSuffix(".raf") }.map { ($0.file as NSString).deletingPathExtension })
                let first = stems.filter { withRAF.contains($0) }.sorted().first ?? stems.sorted().first
                if waitForCamera {
                    phase = .waitingForDevelopMode(imported: summary.saved.count)
                    await waitForDevelopMode(session, selecting: first)
                } else {
                    phase = .finished(text)
                    session.reconnectAfterImport(selecting: first)
                }
            } catch {
                await transport.close()
                phase = .failed(describe(error))
                session.reconnectAfterImport(selecting: nil)
            }
        }
    }

    /// Tries the develop connection every few seconds until the camera answers in RAW CONV. mode (or 5 minutes pass).
    private func waitForDevelopMode(_ session: DevelopSession, selecting stem: String?) async {
        let deadline = ContinuousClock.now + .seconds(300)
        while ContinuousClock.now < deadline, !Task.isCancelled {
            if await session.tryConnectCamera() {
                phase = .idle
                session.focusOnImported(stem)
                return
            }
            try? await Task.sleep(for: .seconds(1))
        }
        if !Task.isCancelled { phase = .finished("Photos imported. Switch the camera to USB RAW CONV. and press Reconnect to develop.") }
    }

    func dismiss() {
        if case .waitingForDevelopMode = phase { task?.cancel() }
        if !isBusy { phase = .idle }
    }

    private func handle(_ e: ImportEvent) {
        switch e {
        case .downloading(let item, let i, let n):
            phase = .downloading(index: i, of: n, name: item.name, fraction: 0)
        case .progress(_, let bytes, let total):
            if case .downloading(let i, let n, let name, _) = phase, let total, total > 0 {
                phase = .downloading(index: i, of: n, name: name, fraction: Double(bytes) / Double(total))
            }
        default:
            break
        }
    }
}

extension DayFormat {
    static func isDay(_ s: String) -> Bool { s.count == 10 && title(s) != s }
}
