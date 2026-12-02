// One shot on disk: the camera's JPEG and/or RAF with the same file stem, e.g. DSCF2041.JPG + DSCF2041.RAF.
import Foundation

struct Photo: Identifiable, Hashable, Sendable {
    /// Folder-relative stem, unique across the library: "2026-12-01/DSCF2041".
    let id: String
    let stem: String
    let folder: URL
    let jpeg: URL?
    let raf: URL?
    let captured: Date?

    var displayName: String { stem }
    var canRender: Bool { raf != nil }

    /// The day folder's name ("2026-12-02").
    var dayName: String { folder.lastPathComponent }
    /// Where final renders wait until they're sent: `<day>/developed/`.
    var developedFolder: URL { folder.appendingPathComponent("developed", isDirectory: true) }
    /// The final render, named exactly like the RAF (DSCF2041.RAF → DSCF2041.JPG) so Photos pairs them.
    var finalRenderURL: URL { developedFolder.appendingPathComponent("\(stem).JPG") }
}

enum PhotoScanner {
    static let jpegExtensions: Set<String> = ["jpg", "jpeg"]
    static let rafExtensions: Set<String> = ["raf"]

    /// Finds photos in `root`. If `root` holds day folders (ImportLibrary's `YYYY-MM-DD` layout), each is scanned;
    /// files sitting directly in `root` are included too. `developed/` and hidden folders are skipped.
    static func scan(_ root: URL) -> [Photo] {
        let fm = FileManager.default
        var folders = [root]
        if let subs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for u in subs where (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true && u.lastPathComponent != "developed" {
                folders.append(u)
            }
        }
        var photos: [Photo] = []
        for folder in folders {
            guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
                                                          options: [.skipsHiddenFiles]) else { continue }
            var byStem: [String: (jpeg: URL?, raf: URL?)] = [:]
            for f in files {
                let ext = f.pathExtension.lowercased()
                let stem = f.deletingPathExtension().lastPathComponent
                if jpegExtensions.contains(ext) { byStem[stem, default: (nil, nil)].jpeg = f }
                if rafExtensions.contains(ext) { byStem[stem, default: (nil, nil)].raf = f }
            }
            let prefix = folder == root ? "" : folder.lastPathComponent + "/"
            for (stem, pair) in byStem {
                let any = pair.jpeg ?? pair.raf!
                let date = (try? any.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                photos.append(Photo(id: prefix + stem, stem: stem, folder: folder, jpeg: pair.jpeg, raf: pair.raf, captured: date))
            }
        }
        // Shooting order: by folder (day), then file name (DSCF numbers count up).
        return photos.sorted { ($0.folder.lastPathComponent, $0.stem) < ($1.folder.lastPathComponent, $1.stem) }
    }
}
