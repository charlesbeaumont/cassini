import AppKit
import ImageIO
import Observation
import SwiftUI

/// The day's photos in one strip. Each thumbnail carries a tiny mark: kept ✓, rejected ✕, in Photos, or nothing yet.
struct FilmstripView: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(session.shownPhotos) { p in
                        FilmstripCell(photo: p, selected: p.id == session.currentID, status: session.status(of: p),
                                      look: session.lookLabel(p), day: session.isAllPhotos ? DayFormat.short(p.dayName) : nil)
                            .id(p.id)
                            .onTapGesture { session.select(p.id) }
                            .contextMenu { Button("Show in Finder", systemImage: "folder") { session.showInFinder(p) } }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
            }
            .onChange(of: session.currentID) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
            .onChange(of: session.filter) { if let id = session.currentID { proxy.scrollTo(id, anchor: .center) } }
        }
    }
}

/// Under the strip, quiet: all of the day's photos, or any mix of the ones still to decide, kept and rejected. No glass
/// here: that's for what floats over the photo, and for Keep and Reject.
struct FilterBar: View {
    @Environment(DevelopSession.self) private var session

    var body: some View {
        if let day = session.day, case let t = session.tally(day), t.pending + t.kept + t.rejected > 0 {
            HStack(spacing: 2) {
                let counts: [Int?] = [nil, t.pending, t.kept, t.rejected]
                ForEach(Array(zip(PhotoFilter.choices, counts).enumerated()), id: \.offset) { _, c in
                    item(c.0.filter, c.0.title, c.1)
                }
                Spacer(minLength: 0)
            }
            .buttonStyle(.accessoryBar)
            .buttonBorderShape(.capsule)
            .padding(.horizontal, 15)  // the text lines up with the first thumbnail
            .padding(.bottom, 8)
        }
    }

    private func item(_ f: PhotoFilter, _ title: String, _ count: Int?) -> some View {
        Toggle(isOn: Binding(get: { session.filter.isOn(f) }, set: { _ in session.toggleFilter(f) })) {
            HStack(spacing: 4) {
                Text(title)
                if let count, count > 0 { Text("\(count)").monospacedDigit().opacity(0.6) }
            }
        }
        .toggleStyle(.button)
    }
}

struct FilmstripCell: View {
    let photo: Photo
    let selected: Bool
    let status: ReviewStatus
    let look: String?
    /// Shown in All Photos, where the strip spans several days.
    var day: String? = nil

    var body: some View {
        VStack(spacing: 5) {
            Group {
                if let thumb = Thumbnails.shared.images[photo.id] {
                    Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color.secondary.opacity(0.12)
                }
            }
            .frame(width: 96, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .saturation(status == .rejected ? 0 : 1)
            .opacity(status == .rejected ? 0.45 : 1)
            .overlay(alignment: .topTrailing) {
                if status != .pending {
                    StatusMark(status: status, size: 14)
                        .background(Circle().fill(.background).padding(1))
                        .padding(4)
                }
            }
            .padding(3)
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5))
            HStack(spacing: 4) {
                if let day { Text(day).foregroundStyle(.tertiary) }
                Text(photo.stem).layoutPriority(1)
                if let look { Text(look).foregroundStyle(.tertiary) }
            }
            .font(.caption2)
            .foregroundStyle(selected ? .primary : .secondary)
            .lineLimit(1)
            // A long recipe name is cut off instead of pushing the thumbnails apart.
            .frame(width: day == nil ? 102 : 120)
        }
        .help(look.map { "\(photo.stem) · \($0)" } ?? photo.stem)
        .task(id: photo.id) { await Thumbnails.shared.load(photo) }
    }
}

@MainActor
@Observable
final class Thumbnails {
    static let shared = Thumbnails()
    private(set) var images: [String: NSImage] = [:]

    func load(_ p: Photo, again: Bool = false) async {
        if !again, images[p.id] != nil { return }
        let src = p.jpeg ?? p.raf ?? p.jpegURL
        let cg = await Task.detached(priority: .utility) { () -> CGImage? in
            guard let s = CGImageSourceCreateWithURL(src as CFURL, nil) else { return nil }
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 240,
                                         kCGImageSourceCreateThumbnailWithTransform: true]
            return CGImageSourceCreateThumbnailAtIndex(s, 0, opts as CFDictionary)
        }.value
        guard let cg else { return }
        images[p.id] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    /// The photo's JPEG was replaced: make its thumbnail again. The old one stays up until then.
    func refresh(_ p: Photo) {
        guard images[p.id] != nil else { return }
        Task { await load(p, again: true) }
    }

    /// After a scan the JPEGs may have changed on disk; thumbnails are made again on demand.
    func reset() { images = [:] }
}
