import FujiKit
import Foundation
import Testing
@testable import Cassini

/// Trying a recipe on a few photos, on the Recipes page.
@MainActor
struct PreviewTests {
    /// The preview belongs to its session, which has to outlive it.
    private static var sessions: [DevelopSession] = []

    /// Four days with two photos each, the Recipes page open at C2.
    func ready(_ engine: FakeEngine = FakeEngine(), connected: Bool = true) async throws -> (Library, DevelopSession, RecipePreview) {
        let lib = try Library()
        for d in 1...4 { for n in 1...2 { try lib.shoot("2026-12-0\(d)", "DSCF\(d)00\(n)") } }
        let s = lib.session(engine)
        Self.sessions.append(s)
        if connected { await connect(s) }
        s.recipePreview.pause = .milliseconds(1)
        s.recipeEditor.show()
        s.recipeEditor.selection = "C2"
        return (lib, s, s.recipePreview)
    }

    func settled(_ p: RecipePreview) async {
        await until("all rendered") { p.photos.count == 3 && !p.photos.contains { p.isRendering($0) || p.isAsShot($0) } }
    }

    @Test func threePhotosFromDifferentDaysWithoutRejectedOnes() async throws {
        let (_, s, p) = try await ready()
        for photo in s.photos where photo.stem.hasSuffix("1") { s.focus(on: photo); s.reject() }
        s.recipeEditor.show()
        for _ in 0..<20 {
            p.shuffle()
            #expect(Set(p.photos.map(\.dayName)).count == 3 && p.photos.allSatisfy { $0.stem.hasSuffix("2") })
        }
        #expect(p.canShuffle)
    }

    @Test func shuffleShowsOthersFirst() async throws {
        let (_, _, p) = try await ready()
        p.refresh()
        let before = Set(p.photos.map(\.id))
        p.shuffle()
        #expect(p.photos.count == 3 && before.isDisjoint(with: p.photos.map(\.id)))
    }

    @Test func rendersTheRecipeAndEachChange() async throws {
        let engine = FakeEngine()
        let (_, s, p) = try await ready(engine)
        p.refresh()
        await settled(p)
        var done = await engine.previews
        let c2 = Look(source: .slot(2), name: "", recipe: s.cameraSlots[1].recipe, extras: RecipeExtras()).renderSettings(Adjustments())
        #expect(done.map(\.photo) == p.photos.map(\.id))
        #expect(done.allSatisfy { $0.settings == c2 })

        // The photo the camera still holds comes first.
        s.recipeEditor.content?.recipe.shadow = 2
        p.refresh()
        await settled(p)
        done = await engine.previews
        #expect(done.count == 6 && done[3].photo == done[2].photo)
        #expect(done[3...].allSatisfy { $0.settings.shadow == 2 })

        // A name changes nothing, and going back or to a recipe seen before is instant.
        s.recipeEditor.content?.name = "Harbour"
        p.refresh()
        s.recipeEditor.revert()
        p.refresh()
        #expect(!p.photos.contains(where: p.isRendering))
        try await Task.sleep(for: .milliseconds(60))
        #expect(await engine.previews.count == 6)
    }

    @Test func quickChangesOnlyRenderTheLast() async throws {
        let engine = FakeEngine(delay: .milliseconds(30))
        let (_, s, p) = try await ready(engine)
        for v in [-2.0, -1, 0, 1, 2] {
            s.recipeEditor.content?.recipe.highlight = v
            p.refresh()
        }
        await settled(p)
        #expect(await engine.previews.map(\.settings.highlight) == [2, 2, 2])
        #expect(await !engine.overlapped)
    }

    @Test func nothingRendersWhileHidden() async throws {
        let engine = FakeEngine(delay: .milliseconds(20))
        let (_, _, p) = try await ready(engine)
        p.refresh()
        p.hide()
        try await Task.sleep(for: .milliseconds(80))
        #expect(await engine.previews.isEmpty)
        p.refresh()
        await settled(p)
    }

    @Test func withoutTheCameraItShowsThemAsShot() async throws {
        let (_, s, p) = try await ready()
        p.refresh()
        await settled(p)
        s.pretend(.noCamera)
        s.recipeEditor.content?.recipe.shadow = 2
        p.refresh()
        #expect(p.photos.allSatisfy { p.isAsShot($0) && !p.isRendering($0) })
        await connect(s)
        p.refresh()
        await settled(p)
    }

    @Test func aFailureIsSaidOnceAndTriedAgainWithTheNextChange() async throws {
        let engine = FakeEngine()
        let (_, s, p) = try await ready(engine)
        await engine.fail(CameraError.invalid("The camera said no."))
        p.refresh()
        await until("all failed") { p.problems.count == 3 }
        #expect(!p.photos.contains(where: p.isRendering) && s.engineKind != nil)
        await engine.fail(nil)
        s.recipeEditor.content?.recipe.shadow = 2
        p.refresh()
        await settled(p)
        #expect(p.problems.isEmpty)
    }

    /// It only looks: no record, no file and no final render changes.
    @Test func changesNothing() async throws {
        let engine = FakeEngine()
        let (lib, s, p) = try await ready(engine)
        let files = { try FileManager.default.subpathsOfDirectory(atPath: lib.root.path).sorted() }
        let before = try files(), records = s.photos.map { s.entry(of: $0) }
        p.refresh()
        await settled(p)
        #expect(try files() == before && s.photos.map { s.entry(of: $0) } == records)
        #expect(await engine.full.isEmpty && s.recipeEditor.isChanged == false)
    }
}
