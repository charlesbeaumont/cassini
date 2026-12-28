// What renders a look. Two implementations:
//   CameraEngine    — the real X100VI over USB (USB RAW CONV./BACKUP RESTORE): reads C1–C7, renders on the camera.
//   SimulatedEngine — no camera: made-up C1–C7 and a Core Image approximation, so the UI can be built and tried.
//
// The session never calls an engine concurrently (see JobQueue): the camera wedges when commands overlap.
import FujiKit
import Foundation
import ImageIO

protocol DevelopEngine: AnyObject, Sendable {
    /// "camera" or "simulated"; stored with every decision.
    var kind: String { get }
    /// Connect and read the camera's C1–C7.
    func connect() async throws -> [Look]
    /// Render `photo` with `settings`. `full` = the full-size file to keep; otherwise a fast preview.
    /// An empty `settings` (`RenderSettings.unchanged`) renders the shot as the camera recorded it.
    func render(_ photo: Photo, settings: RenderSettings, full: Bool) async throws -> Data
    func disconnect() async
}

/// What the camera turned out to be set to.
enum CameraMode: Sendable {
    /// USB RAW CONV./BACKUP RESTORE, with its C1–C7.
    case develop([Look])
    /// USB CARD READER.
    case cardReader
    /// Anything else, by name ("Webcam").
    case other(String)
}

/// The camera on USB: renders in one mode, gives its card in the other.
protocol CameraDriver: DevelopEngine {
    @MainActor var link: any CameraPresence { get }
    /// Asks the connected camera what mode it's in, and reads C1–C7 if it can render. Lets go of it otherwise.
    func identify() async throws -> CameraMode
    /// The card, for an import. Close it with `disconnect`.
    func openCard() async throws -> any PhotoSource
}

enum EngineError: LocalizedError {
    case noRAF(String)
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .noRAF(let n): "\(n) has no RAF file, so it can't be re-rendered. You can still keep the camera JPEG."
        case .unreadable(let n): "Couldn't read the image for \(n)."
        }
    }
}

/// The JPEG inside a RAF: the camera's own rendering at 13 megapixels (X100VI, 4416×2944). Good for looking and comparing.
enum RAFPreview {
    static func jpeg(_ raf: URL) -> Data? {
        // Mapped, so only the preview's few MB are read, not the whole 87 MB file.
        (try? Data(contentsOf: raf, options: .mappedIfSafe)).flatMap(RAFHeader.embeddedJPEG)
    }

    /// Upright, and at most as large as the JPEG in a RAF.
    static func decode(_ jpeg: Data) -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 4416, kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateWithData(jpeg as CFData, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
    }
}

/// Human text for any error, with the camera's wedge hint kept.
func describe(_ error: any Error) -> String {
    if let e = error as? RawConvError { return e.description }
    if let e = error as? CameraError { return e.reason }
    if let e = error as? LocalizedError, let d = e.errorDescription { return d }
    return "\(error)"
}

func isWedge(_ error: any Error) -> Bool { (error as? RawConvError)?.isWedge ?? false }

/// The camera went away (unplugged, switched off, or changed mode).
func isDisconnect(_ error: any Error) -> Bool {
    switch error as? CameraError {
    case .disconnected, .noCamera: true
    default: false
    }
}
