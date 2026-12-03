// Send a decided day to Apple Photos, then tidy the folder.
//
// Each kept photo becomes ONE item in Photos: the final JPEG (your render, or the camera JPEG for "As shot") as the
// main image and the RAF alongside it, both with the camera's file name. That is how Photos stores a RAW+JPEG pair
// (PHAssetCreationRequest: `.photo` = JPEG, `.alternatePhoto` = RAW; Photos shows the JPEG and keeps the RAW).
//
// Only after a photo is safely in Photos is its folder tidied:
//   kept + rendered  camera JPEG → Trash, developed/<name>.JPG → <day>/<name>.JPG  (folder = RAF + final JPEG)
//   kept as shot     nothing to tidy
//   rejected         RAF + JPEG → Trash (recoverable from the Trash; never deleted outright)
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
    var isVisible: Bool { phase != .idle }
    var isBusy: Bool {
        switch phase {
        case .rendering, .sending: true
        default: false
        }
    }

    /// Step 1: show what will happen.
    func ask(_ day: String, session: DevelopSession) {
        let t = session.tally(day)
        // A single day goes once it's fully decided; All Photos sends what's decided and leaves the rest for later.
        let all = day == DevelopSession.allPhotos
        guard all || t.pending == 0, t.kept > 0 || t.rejected > 0 else { return }
        phase = .confirming(day: day, keep: t.kept, reject: t.rejected, later: all ? t.pending : 0)
    }

    func cancel() { if !isBusy { phase = .idle } }

    /// Step 2: renders finish, photos go to Photos one by one, then the folder is tidied.
    func send(_ day: String, session: DevelopSession) {
        Task { @MainActor in
            // Every kept photo with a look needs its final render first.
            session.renderMissing(on: day)
            while session.fullPending > 0 {
                phase = .rendering(left: session.fullPending)
                try? await Task.sleep(for: .milliseconds(250))
            }
            let photos = session.photos(on: day)
            let kept = photos.filter { session.reviews.status(of: $0) == .kept }
            let rejected = photos.filter { session.reviews.status(of: $0) == .rejected }
            if let missing = kept.first(where: { finalJPEG($0, session) == nil }) {
                phase = .failed("\(missing.stem) has no final JPEG yet\(session.entry(of: missing)?.error.map { ": \($0)" } ?? ""). Connect the camera so it can render, then send again.")
                return
            }

            if !kept.isEmpty {
                let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                guard status == .authorized || status == .limited else {
                    phase = .failed("Cassini isn't allowed to add to Photos. System Settings › Privacy & Security › Photos › Cassini › Add Photos Only.")
                    return
                }
            }

            var sent = 0
            for (i, p) in kept.enumerated() {
                phase = .sending(index: i + 1, of: kept.count)
                guard let jpeg = finalJPEG(p, session) else { continue }
                do {
                    let id = try await PhotosWriter.add(jpeg: jpeg, raf: p.raf, stem: p.stem)
                    try tidyKept(p, finalJPEG: jpeg)
                    session.reviews.update(p) { e in
                        e.status = .sent; e.sentAt = ReviewStore.now(); e.photosAssetID = id; e.output = nil
                    }
                    sent += 1
                    session.touched()
                } catch {
                    phase = .failed("\(p.stem) couldn't be added to Photos: \(error.localizedDescription). \(sent) of \(kept.count) were sent; send again to continue.")
                    session.rescan()
                    return
                }
            }

            var trashed = 0
            for p in rejected {
                for url in [p.raf, p.jpeg].compactMap({ $0 }) where (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil {
                    trashed += 1
                }
            }
            for folder in Set(photos.map(\.developedFolder)) { Self.removeIfEmpty(folder) }

            session.rescan()
            session.flash(Toast(text: "\(sent) sent to Photos", icon: "photo.on.rectangle.angled", tint: .sent))
            phase = .finished("\(sent) photo\(sent == 1 ? "" : "s") added to Photos as RAW+JPEG."
                + (rejected.isEmpty ? "" : " \(rejected.count) rejected photo\(rejected.count == 1 ? "" : "s") moved to the Trash."))
            _ = trashed
        }
    }

    /// The JPEG that goes to Photos: the render, or the camera JPEG when the look is "As shot".
    private func finalJPEG(_ p: Photo, _ session: DevelopSession) -> URL? {
        guard let e = session.reviews.entry(for: p) else { return p.jpeg }
        let asShot = Look.slot(forLabel: e.look) == 0 && (e.adjustments ?? Adjustments()).isNeutral
        if asShot { return p.jpeg }
        let render = p.finalRenderURL
        return e.output != nil && FileManager.default.fileExists(atPath: render.path) ? render : nil
    }

    /// The folder ends with just the RAF and the final JPEG, both under the camera's name.
    private func tidyKept(_ p: Photo, finalJPEG: URL) throws {
        guard finalJPEG == p.finalRenderURL else { return }
        let dest = p.folder.appendingPathComponent("\(p.stem).JPG")
        if let camera = p.jpeg { try FileManager.default.trashItem(at: camera, resultingItemURL: nil) }
        if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.trashItem(at: dest, resultingItemURL: nil) }
        try FileManager.default.moveItem(at: finalJPEG, to: dest)
    }

    private static func removeIfEmpty(_ folder: URL) {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        if items.filter({ $0 != ".DS_Store" }).isEmpty { try? FileManager.default.removeItem(at: folder) }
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
