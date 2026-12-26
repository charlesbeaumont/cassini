import FujiKit
import Foundation
import Testing
@testable import Cassini

/// The Recipes page and your own recipes.
@MainActor
struct RecipeTests {
    let day = "2026-12-01"
    let mine = CameraRecipe(recipe: Recipe(name: "Harbour", filmSim: .classicNeg, grain: .weakSmall, highlight: -1), extras: RecipeExtras(smoothSkin: .weak))

    func ready(_ engine: FakeEngine = FakeEngine()) async throws -> (Library, DevelopSession) {
        let lib = try Library()
        try lib.shoot(day, "DSCF0001")
        let s = lib.session(engine)
        await connect(s)
        s.select("\(day)/DSCF0001")
        return (lib, s)
    }

    func add(_ r: CameraRecipe, _ s: DevelopSession) {
        s.recipeEditor.new()
        s.recipeEditor.content = r
        s.recipeEditor.save()
    }

    @Test func aNewRecipeIsSavedUsedAndRemembered() async throws {
        let engine = FakeEngine()
        let (lib, s) = try await ready(engine)
        s.recipeEditor.new()
        #expect(s.recipeEditor.isShown && s.recipeEditor.isNew && s.recipeEditor.hasUnsaved)
        #expect(s.recipeEditor.mine.map(\.name) == ["New Recipe"] && s.savedRecipes.isEmpty)
        s.recipeEditor.content = mine
        s.recipeEditor.save()
        #expect(s.savedRecipes.map(\.content) == [mine] && !s.recipeEditor.hasUnsaved && !s.recipeEditor.isNew)
        #expect(s.recipeEditor.mine.count == 1)

        s.pick(s.listedRecipes[0])
        #expect(s.currentLook.name == "Harbour" && s.currentLook.content == mine && s.currentLook.slot == nil)
        s.keep()
        await until("rendered") { s.fullPending == 0 && s.isFinished(s.current!) }
        var want = RenderSettings(recipe: mine.recipe)
        (want.smoothSkin, want.dRangePriority) = (.weak, 0)
        #expect(await engine.full.last == want)

        let later = lib.session()
        later.select("\(day)/DSCF0001")
        #expect(later.savedRecipes.map(\.content) == [mine])
        #expect(later.currentLook == later.savedRecipes[0].look && later.isFinished(later.current!))
        #expect(later.lookLabel(later.current!) == "Harbour")
    }

    @Test func changingOrDeletingARecipeLeavesPhotosAlone() async throws {
        let (_, s) = try await ready()
        add(mine, s)
        s.pick(s.listedRecipes[0])
        s.keep()
        await until("rendered") { s.fullPending == 0 && s.isFinished(s.current!) }

        s.recipeEditor.content?.recipe.highlight = 2
        s.recipeEditor.save()
        #expect(s.savedRecipes.count == 1 && s.savedRecipes[0].content.recipe.highlight == 2)
        #expect(s.currentLook.content == mine && s.lookHasChanged && s.isFinished(s.current!))

        s.recipeEditor.delete()
        #expect(s.savedRecipes.isEmpty && s.recipeEditor.selection == "C1")
        #expect(s.listedRecipes.map(\.content) == [mine] && !s.lookHasChanged && s.isFinished(s.current!))
    }

    /// Changes stay with their recipe while you look at others, and Revert takes back only that one's.
    @Test func changesWaitUntilSavedOrReverted() async throws {
        let (_, s) = try await ready()
        add(mine, s)
        let id = s.savedRecipes[0].look.id, e = s.recipeEditor
        e.content?.recipe.color = 3
        e.selection = "C2"
        e.content?.recipe.clarity = 4
        e.selection = id
        #expect(e.content?.recipe.color == 3 && e.isChanged(id) && e.isChanged("C2"))
        e.revert()
        #expect(e.content == mine && !e.isChanged(id) && e.isChanged("C2"))
        // Setting a value back by hand is no change either.
        e.content?.recipe.color = 1
        e.content?.recipe.color = 0
        #expect(!e.isChanged)
        e.new()
        e.revert()
        #expect(e.mine.count == 1 && e.selection != nil)
    }

    /// Reminders are saved with the recipe, can be changed on their own, and change no render.
    @Test func exposureAndISOAreReminders() async throws {
        let (lib, s) = try await ready()
        add(mine, s)
        s.recipeEditor.content?.setExposure(from: 0)
        s.recipeEditor.content?.setExposure(to: 3)
        s.recipeEditor.content?.isoMax = 1600
        #expect(s.recipeEditor.isChanged)
        s.recipeEditor.save()
        #expect(!s.recipeEditor.isChanged && s.recipeEditor.content?.reminder == "Meant for exposure 0 to +1, up to ISO 1600")
        #expect(lib.session().savedRecipes[0].content == s.recipeEditor.content)
        #expect(s.savedRecipes[0].look == SavedRecipe(id: s.savedRecipes[0].id, content: mine).look)
        // The ends never cross.
        s.recipeEditor.content?.setExposure(to: -2)
        #expect(s.recipeEditor.content?.exposureFrom == -2)
        s.recipeEditor.content?.setExposure(from: nil)
        #expect(s.recipeEditor.content?.reminder == "Meant for up to ISO 1600")
    }

    /// Recipes.json from before the reminders existed.
    @Test func recipesWithoutRemindersStillLoad() throws {
        let data = try JSONEncoder().encode(mine)
        #expect(!String(decoding: data, as: UTF8.self).contains("isoMax"))
        #expect(try JSONDecoder().decode(CameraRecipe.self, from: data) == mine)
    }

    @Test func kelvinGoesWithItsWhiteBalance() {
        var c = mine
        c.whiteBalance = .mode(.kelvin)
        #expect(c.recipe.kelvin == 5500)
        c.whiteBalance = .mode(.shade)
        #expect(c.recipe.kelvin == 0)
    }

    /// FujiKit has no name for Auto White Priority, so its code has to reach the camera's RAW conversion unchanged.
    @Test func autoWhitePriorityReachesTheRender() throws {
        var c = mine
        c.whiteBalance = .mode(.kelvin)
        c.whiteBalance = .whitePriority
        #expect(c.whiteBalance == .whitePriority && c.recipe.kelvin == 0)
        let base = try D185Profile(Data([29, 0, 0]) + Data(count: 29 * 4 + 1))
        func mode(_ look: Look, _ adj: Adjustments = .none) throws -> Int32 {
            try D185Patch.apply(look.renderSettings(adj), to: base, layout: .full).profile[D185Layout.full.whiteBalance]
        }
        let white = Look(source: .slot(5), name: "White", recipe: c.recipe, extras: c.extras)
        #expect(try mode(white) == 0x8020)
        #expect(try mode(white, Adjustments(whiteBalance: .mode(.auto))) == 2)
        #expect(try mode(white, Adjustments(whiteBalance: .mode(.kelvin), kelvin: 4000)) == 0x8007)
        #expect(white.renderSettings(Adjustments(whiteBalance: .asShot)).raw == nil)
        c.whiteBalance = .mode(.auto)
        let auto = Look(source: .slot(5), name: "Auto", recipe: c.recipe, extras: c.extras)
        #expect(c.extras == mine.extras)
        #expect(try mode(auto) == 2)
        #expect(try mode(auto, Adjustments(whiteBalance: .whitePriority)) == 0x8020)
        #expect(auto.asRecipe(Adjustments(whiteBalance: .whitePriority))?.content.whiteBalance == .whitePriority)
        #expect(white.asRecipe(Adjustments(whiteBalance: .mode(.shade)))?.content.whiteBalance == .mode(.shade))
    }

    /// Records name white balances as they did before Auto White Priority was added.
    @Test func whiteBalancesAreSavedByName() throws {
        for wb in WhiteBalanceSetting.forRecipes + [.asShot] {
            let data = try JSONEncoder().encode(Adjustments(whiteBalance: wb))
            #expect(try JSONDecoder().decode(Adjustments.self, from: data).whiteBalance == wb)
        }
        for (name, wb) in [("As Shot", WhiteBalanceSetting.asShot), ("Auto Ambience", .mode(.autoAmbience)), ("Auto White Priority", .whitePriority)] {
            #expect(try JSONDecoder().decode(Adjustments.self, from: Data(#"{"exposure":0,"white_balance":"\#(name)"}"#.utf8)).whiteBalance == wb)
        }
        #expect(!String(decoding: try JSONEncoder().encode(mine), as: UTF8.self).contains("whitePriority"))
    }

    @Test func savingAPhotosRecipeKeepsWhatARecipeCanHold() async throws {
        let (_, s) = try await ready()
        s.pick(slot: 3)
        var d = s.draft
        d.adjustments = Adjustments(exposure: 1, grain: .strongLarge, smoothSkin: .weak, whiteBalance: .mode(.kelvin), kelvin: 4300, clarity: 3)
        s.draft = d
        s.recipeEditor.from(s.currentLook, s.draft.adjustments)
        #expect(s.recipeEditor.leftOut[s.recipeEditor.selection!] == ["Exposure"])
        s.recipeEditor.content?.name = "From C3 "
        s.recipeEditor.save()
        var want = SimulatedEngine.slots[2]
        (want.name, want.why, want.grain, want.whiteBalance, want.kelvin, want.clarity) = ("From C3", SimulatedEngine.slots[2].why, .strongLarge, .kelvin, 4300, 3)
        #expect(s.savedRecipes.map(\.content) == [CameraRecipe(recipe: want, extras: RecipeExtras(smoothSkin: .weak))])
        #expect(s.currentLook.slot == 3 && s.draft == d)
    }

    @Test func asShotHasNothingToSave() async throws {
        let (_, s) = try await ready()
        s.recipeEditor.from(s.currentLook, s.draft.adjustments)
        #expect(!s.recipeEditor.isShown && !s.recipeEditor.hasUnsaved)
    }

    @Test func aRecipeNeedsAName() async throws {
        let (_, s) = try await ready()
        s.recipeEditor.new()
        s.recipeEditor.content?.name = "  "
        s.recipeEditor.save()
        #expect(!s.recipeEditor.canSave && s.savedRecipes.isEmpty && s.recipeEditor.isNew)
    }

    /// A photo edited before Cassini knew these settings keeps its record, its finished JPEG and its look.
    @Test func olderRecordsStayFinished() async throws {
        let old = #"{"recipe":{"name":"A","film_sim":"Velvia","grain":"Off","color_chrome":"Off","color_chrome_fx_blue":"Off","white_balance":"Auto","kelvin":0,"wb_shift_r":0,"wb_shift_b":0,"dynamic_range":"DR100","highlight":0,"shadow":0,"color":0,"sharpness":0,"noise_reduction":0,"clarity":0},"adjustments":{"exposure":0}}"#
        let f = try JSONDecoder().decode(Finish.self, from: Data(old.utf8))
        #expect(f.extras == nil && f.renderSettings.smoothSkin == nil && f.renderSettings.dRangePriority == nil)
        #expect(f == Finish(recipe: Recipe(name: "A", filmSim: .velvia)))
    }

    /// After an import, the new photos are shown, not the Recipes page.
    @Test func goingToAPhotoLeavesThePage() async throws {
        let (_, s) = try await ready()
        s.recipeEditor.show()
        s.focus(on: s.photos.first)
        #expect(!s.recipeEditor.isShown)
    }
}
