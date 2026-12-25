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

    /// Cassini's own records. Any other library folder (tests, demo) keeps its own in a hidden folder inside it.
    static func supportFolder(for root: URL) -> URL {
        guard isMainLibrary(root) else { return root.appendingPathComponent(".cassini", isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cassini", isDirectory: true)
    }

    /// Moves a file to the Trash and says where it went. Test and demo libraries use a hidden folder of their own, so
    /// they never fill up your Trash.
    static func trash(for root: URL) -> (URL) throws -> URL? {
        if isMainLibrary(root) {
            return { url in
                var result: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &result)
                return result as URL?
            }
        }
        let bin = root.appendingPathComponent(".cassini/Trash", isDirectory: true)
        return { url in
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            let dest = bin.appendingPathComponent("\(UUID().uuidString.prefix(8))-\(url.lastPathComponent)")
            try FileManager.default.moveItem(at: url, to: dest)
            return dest
        }
    }

    private static func isMainLibrary(_ root: URL) -> Bool {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
        return root.standardizedFileURL.path == pictures.appendingPathComponent("Cassini").standardizedFileURL.path
    }

    /// Developer only: `CASSINI_SIMULATOR=1 make run` renders with Core Image stand-ins instead of the camera.
    static var useSimulator: Bool { env["CASSINI_SIMULATOR"] == "1" }

    /// Developer only: `CASSINI_DEMO=1` opens generated demo photos (implies the simulator).
    static var useDemo: Bool { env["CASSINI_DEMO"] == "1" }
}
