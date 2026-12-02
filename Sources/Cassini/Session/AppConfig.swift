// Where things live, and the developer switches that never appear in the UI.
import Foundation

enum AppConfig {
    private static var env: [String: String] { ProcessInfo.processInfo.environment }

    /// Your library: ~/Pictures/Cassini/<YYYY-MM-DD>/ (CASSINI_FOLDER overrides it, for tests).
    static var libraryRoot: URL {
        if let path = env["CASSINI_FOLDER"] { return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true) }
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
        return pictures.appendingPathComponent("Cassini", isDirectory: true)
    }

    /// Developer only: `CASSINI_SIMULATOR=1 make run` renders with Core Image stand-ins instead of the camera.
    static var useSimulator: Bool { env["CASSINI_SIMULATOR"] == "1" }

    /// Developer only: `CASSINI_DEMO=1` opens generated demo photos (implies the simulator).
    static var useDemo: Bool { env["CASSINI_DEMO"] == "1" }
}
