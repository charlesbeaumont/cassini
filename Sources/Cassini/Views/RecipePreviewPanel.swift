import SwiftUI

/// The right side of the Recipes page: the recipe you're editing, on three of your own photos.
struct RecipePreviewPanel: View {
    @Environment(DevelopSession.self) private var session

    /// As wide as three landscape photos below each other allow, leaving the settings enough room.
    static func width(in page: CGSize) -> CGFloat {
        let photo = (page.height - 160) / CGFloat(RecipePreview.count) * 1.5
        return max(240, min(photo + 32, page.width * 0.4, page.width - 230 - 390))
    }

    /// Everything that makes the pictures out of date.
    private struct Trigger: Equatable { let recipe: Finish?, camera: String?, photos: [String] }

    var body: some View {
        let preview = session.recipePreview
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Preview").font(.headline)
                    Spacer()
                    Button { preview.shuffle() } label: { Label("Shuffle", systemImage: "shuffle") }
                        .buttonBorderShape(.capsule)
                        .disabled(!preview.canShuffle)
                        .help("Try the recipe on other photos")
                }
                if preview.photos.isEmpty {
                    note("Import photos with their RAF to try recipes on them.")
                } else if session.engineKind == nil {
                    note("Connect the camera in RAW CONV. mode to see the recipe on these photos and to upload it.")
                }
                ForEach(preview.photos) { picture($0) }
            }
            .padding(16)
        }
        .onChange(of: Trigger(recipe: preview.recipe, camera: session.engineKind, photos: session.photos.map(\.id)), initial: true) { preview.refresh() }
        .onDisappear { preview.hide() }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func picture(_ p: Photo) -> some View {
        let preview = session.recipePreview
        VStack(alignment: .leading, spacing: 5) {
            Group {
                if let img = preview.images[p.id] {
                    Image(nsImage: img).resizable().scaledToFit()
                } else {
                    Rectangle().fill(.quaternary).aspectRatio(1.5, contentMode: .fit)
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay(alignment: .topTrailing) {
                if preview.isRendering(p) {
                    ProgressView().controlSize(.small).padding(7).glassEffect(.regular, in: .circle).padding(8).help("Rendering on the camera…")
                }
            }
            HStack(spacing: 6) {
                Text(p.stem)
                if preview.isAsShot(p) { Text("As shot").foregroundStyle(.tertiary) }
            }
            .font(.caption).foregroundStyle(.secondary)
            if let problem = preview.problems[p.id] { Text(problem).font(.caption).foregroundStyle(.orange).lineLimit(3) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(p.stem), \(preview.isAsShot(p) ? "as shot" : "with this recipe")\(preview.isRendering(p) ? ", rendering" : "")")
    }
}
