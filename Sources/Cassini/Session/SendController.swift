// Send a decided day to Apple Photos.
//
// Each kept photo becomes ONE item in Photos: the final JPEG (your render, or the camera JPEG for "As shot") as the
// main image and the RAF alongside it, both with the camera's file name. That is how Photos stores a RAW+JPEG pair
// (PHAssetCreationRequest: `.photo` = JPEG, `.alternatePhoto` = RAW; Photos shows the JPEG and keeps the RAW).
//
// The day's folder already holds exactly what is sent: the RAF and the final JPEG. Rejected photos move to the Trash
// (RAF + JPEG, recoverable; never deleted outright) once the kept ones are safely in Photos.
import AppKit
import Foundation
import Observation
import Photos

@MainActor
@Observable
final class SendController {
    enum Phase: Equatable {
        case idle
        /// `later`: undecided photos that stay behind (All Photos sends whatever is decided).
        case confirming(day: String, keep: Int, reject: Int, later: Int)
        case rendering(left: Int)
        case sending(index: Int, of: Int)
        case finished(String)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    /// Adding to Photos, replaceable in tests.
    var allowed: @MainActor () async -> Bool = {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return status == .authorized || status == .limited
    }
    var add: @MainActor (_ jpeg: URL, _ raf: URL?, _ stem: String) async throws -> String = {
        try await PhotosWriter.add(jpeg: $0, raf: $1, stem: $2)
    }
    var isVisible: Bool { phase != .idle }
    var isBusy: Bool {
        switch phase {
        case .rendering, .sending: true
        default: false
        }
    }

    /// Step 1: show what will happen.
    func ask(_ day: String, session: DevelopSession) {
        guard !isBusy, !session.importer.isBusy else { return }
        let t = session.tally(day)
        // A single day goes once it's fully decided; All Photos sends what's decided and leaves the rest for later.
        let all = day == DevelopSession.allPhotos
        guard all || t.pending == 0, t.kept > 0 || t.rejected > 0 else { return }
        phase = .confirming(day: day, keep: t.kept, reject: t.rejected, later: all ? t.pending : 0)
    }

    func cancel() { if !isBusy { phase = .idle } }

    /// Step 2: renders finish, photos go to Photos one by one, then the rejected ones go to the Trash.
    @discardableResult
    func send(_ day: String, session: DevelopSession) -> Task<Void, Never>? {
        guard !isBusy else { return nil }
        phase = .rendering(left: session.fullPending)
        return Task { @MainActor in
            // Every kept photo with a look needs its final render first.
            session.renderMissing(on: day)
            while session.fullPending > 0 {
                phase = .rendering(left: session.fullPending)
                try? await Task.sleep(for: .milliseconds(250))
            }
            let photos = session.photos(on: day)
            let kept = photos.filter { session.store.status(of: $0) == .kept }
            let rejected = photos.filter { session.store.status(of: $0) == .rejected }
            if let missing = kept.first(where: { !session.isFinished($0) }) {
                phase = .failed("\(missing.stem) has no final JPEG yet\(session.entry(of: missing)?.error.map { ": \($0)" } ?? ""). Connect the camera so it can render, then send again.")
                return
            }

            if !kept.isEmpty {
                guard await allowed() else {
                    phase = .failed("Cassini isn't allowed to add to Photos. System Settings › Privacy & Security › Photos › Cassini › Add Photos Only.")
                    return
                }
            }

            var sent = 0
            for (i, p) in kept.enumerated() {
                // Only what's still decided this way.
                guard session.store.status(of: p) == .kept, session.isFinished(p) else { continue }
                phase = .sending(index: i + 1, of: kept.count)
                do {
                    let id = try await add(p.jpegURL, p.raf, p.stem)
                    // Recorded right away, before anything else can go wrong: sending again must not add it twice.
                    let saved = session.store.update(p) { e in
                        e.status = .sent; e.sentAt = Stamp.now(); e.photosAssetID = id; e.error = nil
                    }
                    sent += 1
                    session.touched()
                    guard saved else {
                        phase = .failed("\(p.stem) is in Photos, but Cassini couldn't save that. Free up disk space before you quit, or it may be sent twice.")
                        return
                    }
                } catch {
                    phase = .failed("\(p.stem) couldn't be added to Photos: \(error.localizedDescription). \(sent) of \(kept.count) were sent; send again to continue.")
                    session.rescan()
                    return
                }
            }

            var notTrashed = 0
            for p in rejected where session.store.status(of: p) == .rejected {
                for url in [p.raf, p.jpeg].compactMap({ $0 }) {
                    do { _ = try session.trash(url) } catch { notTrashed += 1 }
                }
            }

            session.rescan()
            session.flash(Toast(text: "\(sent) sent to Photos", icon: "photo.on.rectangle.angled", tint: .sent))
            let trashedPhotos = rejected.isEmpty ? "" : notTrashed > 0
                ? " \(notTrashed) rejected file\(notTrashed == 1 ? "" : "s") couldn't be moved to the Trash."
                : " \(rejected.count) rejected photo\(rejected.count == 1 ? "" : "s") moved to the Trash."
            phase = .finished("\(sent) photo\(sent == 1 ? "" : "s") added to Photos as RAW+JPEG." + trashedPhotos)
        }
    }

}

/// Talks to PhotoKit off the main actor. PhotoKit runs the change block on its own transaction queue, so the block
/// must not be main-actor isolated (Swift 6 traps when isolated code runs on the wrong queue).
enum PhotosWriter {
    /// One Photos item: the JPEG as the photo, the RAF as its RAW alternate. Returns the new asset's identifier.
    nonisolated static func add(jpeg: URL, raf: URL?, stem: String) async throws -> String {
        // The JPEG goes in as data and the RAW as a file: the combination reported to work for RAW+JPEG pairs.
        let data = try Data(contentsOf: jpeg)
        let box = IDBox()
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            let request = PHAssetCreationRequest.forAsset()
            let photo = PHAssetResourceCreationOptions()
            photo.originalFilename = "\(stem).JPG"
            request.addResource(with: .photo, data: data, options: photo)
            if let raf {
                let raw = PHAssetResourceCreationOptions()
                raw.originalFilename = raf.lastPathComponent
                raw.shouldMoveFile = false
                request.addResource(with: .alternatePhoto, fileURL: raf, options: raw)
            }
            box.id = request.placeholderForCreatedAsset?.localIdentifier
        }
        return box.id ?? ""
    }
}

private final class IDBox: @unchecked Sendable { var id: String? }
