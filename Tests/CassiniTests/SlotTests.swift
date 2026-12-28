import FujiKit
import Foundation
import Synchronization
import Testing
@testable import Cassini

/// A pretend X100VI at the USB level: seven slots of raw properties behind the slot cursor.
final class FakeBody: PTPTransport, @unchecked Sendable {
    struct Slot: Equatable { var name: Data; var props: [UInt16: Data] }
    struct State {
        var slots: [Int: Slot] = [:]
        var cursor = 1
        /// Answers OK and stays on the slot it's on.
        var stuck = false
        var model = "X100VI", firmware = "1.31", serial = "TEST0001"
        /// Names and settings written, the slot cursor aside.
        var writes: [(slot: Int, id: UInt16)] = []
        var refuse: Set<UInt16> = []
        /// DR needs a high enough ISO.
        var highestDR = 400
        /// Answers OK and keeps the old value.
        var ignore: Set<UInt16> = []
        /// The cable is pulled after this many writes.
        var unplugAfter: Int?
        /// Writing also changes this slot.
        var disturbs: Int?
    }
    let state: Mutex<State>

    init() {
        var s = State()
        for (i, r) in SimulatedEngine.slots.enumerated() {
            var props = Dictionary(SlotEncoder.presetProps(PresetValues(recipe: r)).map { ($0.propID, $0.bytes) }, uniquingKeysWith: { _, b in b })
            // Like the real one, every slot answers for all of them, also the ones not in use.
            for id in [FujiProp.color, FujiProp.colorTemperature, FujiProp.monoWarmCool, FujiProp.monoMagentaGreen] where props[id] == nil {
                props[id] = id == FujiProp.colorTemperature ? PTPPack.u16(6500) : PTPPack.i16(0)
            }
            s.slots[i + 1] = Slot(name: PTPPack.string(r.cameraName), props: props)
        }
        state = Mutex(s)
    }

    func change(_ body: (inout State) -> Void) { state.withLock { body(&$0) } }
    var slots: [Int: Slot] { state.withLock { $0.slots } }
    var writes: [(slot: Int, id: UInt16)] { state.withLock { $0.writes } }

    func open(timeout: Duration) async throws {}
    func close() async {}

    func transact(_ operation: UInt16, params: [UInt32], dataOut: Data?, timeout: Duration?) async throws -> PTPResult {
        try state.withLock { s in
            let ok = PTP.Response.ok, no = PTP.Response.generalError
            if operation == PTP.Op.getDeviceInfo {
                var i = PTPDeviceInfo()
                (i.model, i.deviceVersion, i.serialNumber, i.properties) = (s.model, s.firmware, s.serial, [FujiProp.slot])
                return PTPResult(code: ok, data: i.encoded())
            }
            let id = UInt16(params[0])
            guard let data = dataOut else {
                if id == FujiProp.slot { return PTPResult(code: ok, data: PTPPack.u16(s.cursor)) }
                let slot = s.slots[s.cursor]!
                var v = id == FujiProp.name ? slot.name : slot.props[id]
                if id == FujiProp.dynamicRange, slot.props[FujiProp.dRangePriority] != PTPPack.u16(0) { v = PTPPack.u16(0xFFFF) }
                return v.map { PTPResult(code: ok, data: $0) } ?? PTPResult(code: no)
            }
            if id == FujiProp.slot {
                if !s.stuck { s.cursor = Int(data[data.startIndex]) }
                return PTPResult(code: ok)
            }
            if let n = s.unplugAfter, s.writes.count >= n { throw CameraError.disconnected("cable pulled") }
            if s.refuse.contains(id) { return PTPResult(code: no) }
            func value(_ id: UInt16) -> Int { s.slots[s.cursor]!.props[id].map { RawProp(id: id, bytes: $0).intValue ?? 0 } ?? 0 }
            // What the real one refuses: settings that don't go with the slot's film simulation, white balance or priority.
            let mono = FujiFilmSim.monochromeCodes.contains(value(FujiProp.filmSimulation))
            if id == FujiProp.color, mono { return PTPResult(code: no) }
            if [FujiProp.monoWarmCool, FujiProp.monoMagentaGreen].contains(id), !mono { return PTPResult(code: no) }
            if id == FujiProp.colorTemperature, value(FujiProp.whiteBalance) & 0xFFFF != FujiWB.colorTemp { return PTPResult(code: no) }
            if [FujiProp.dynamicRange, FujiProp.highlight, FujiProp.shadow].contains(id), value(FujiProp.dRangePriority) != 0 { return PTPResult(code: no) }
            if id == FujiProp.dynamicRange, Int(data[data.startIndex]) | Int(data[data.startIndex + 1]) << 8 > s.highestDR { return PTPResult(code: no) }
            s.writes.append((s.cursor, id))
            if s.ignore.contains(id) { return PTPResult(code: ok) }
            if id == FujiProp.name { s.slots[s.cursor]!.name = data } else { s.slots[s.cursor]!.props[id] = data }
            if let d = s.disturbs { s.slots[d]!.props[FujiProp.sharpness] = PTPPack.i16(40) }
            return PTPResult(code: ok)
        }
    }
}

/// The app's own slot code on that body; renders are made up.
actor BodyEngine: SlotEditor {
    nonisolated let kind = "camera"
    let camera: FujiCamera
    init(_ body: FakeBody) { camera = FujiCamera(transport: body, timing: .immediate) }
    func connect() async throws -> [Look] {
        try await camera.connect()
        return try await camera.readAll().map(Look.init(snapshot:))
    }
    func render(_ photo: Photo, settings: RenderSettings, full: Bool) async throws -> Data { Pixel.jpeg(90) }
    func disconnect() async {}
    func readSlot(_ n: Int) async throws -> SlotSnapshot { try await CameraSlots(camera: camera).read(n) }
    func writeSlot(_ s: SlotSnapshot) async throws { try await CameraSlots(camera: camera).write(s) }
}

@MainActor
struct SlotTests {
    let day = "2026-12-01"
    let harbour = Recipe(name: "Harbour Morning Light", filmSim: .classicChrome, grain: .strongSmall, colorChrome: .weak, whiteBalance: .kelvin, kelvin: 5200,
                         wbShiftR: 1, wbShiftB: -6, dynamicRange: .dr400, highlight: -1, shadow: 0.5, color: 2, noiseReduction: -4, clarity: -2)

    func ready(_ body: FakeBody) async throws -> (Library, DevelopSession) {
        let lib = try Library()
        try lib.shoot(day, "DSCF0001")
        let s = DevelopSession()
        s.engineOverride = .simulator
        s.makeSimulator = { BodyEngine(body) }
        s.open(lib.root)
        await connect(s)
        s.select("\(day)/DSCF0001")
        return (lib, s)
    }

    func problems(_ s: DevelopSession) -> [String]? {
        switch s.slots.phase {
        case .done(_, let p), .undone(_, let p): p
        default: nil
        }
    }
    func failure(_ s: DevelopSession) -> String? { if case .failed(let t) = s.slots.phase { t } else { nil } }

    /// A recipe of your own, uploaded to a slot.
    func put(_ r: Recipe, _ slot: Int, _ s: DevelopSession, _ x: RecipeExtras = RecipeExtras()) async {
        s.recipeEditor.new()
        s.recipeEditor.content = CameraRecipe(recipe: r, extras: x)
        s.slots.ask(slot)
        await s.slots.confirm(session: s)?.value
    }

    @Test func askingWritesNothing() async throws {
        let body = FakeBody()
        let (_, s) = try await ready(body)
        s.recipeEditor.show()
        s.recipeEditor.selection = "C4"
        #expect(s.slots.confirm(session: s) == nil)
        s.slots.ask(4)
        #expect(s.slots.phase == .confirming(4))
        // Looking at another recipe, or changing this one, takes the question back.
        s.recipeEditor.selection = "C2"
        #expect(s.slots.phase == .idle)
        s.slots.ask(2)
        s.recipeEditor.content?.recipe.color = 3
        #expect(s.slots.phase == .idle && s.slots.confirm(session: s) == nil && body.writes.isEmpty)
    }

    @Test func uploadsOneSlotAndUndoesItExactly() async throws {
        let body = FakeBody()
        let (lib, s) = try await ready(body)
        let before = body.slots
        await put(harbour, 4, s)
        #expect(s.slots.phase == .done(4, problems: []))
        #expect(Set(body.writes.map(\.slot)) == [4])
        #expect(!body.writes.contains { [FujiProp.imageSize, FujiProp.imageQuality].contains($0.id) })
        #expect(body.slots.filter { $0.key != 4 } == before.filter { $0.key != 4 })
        var want = harbour
        want.name = "Harbour Mornin"
        #expect(s.looks[4].recipe == want && s.cameraSlots[3].recipe == want)
        #expect(!lib.exists(".cassini/Slot Backups"))

        await s.slots.undo(session: s)?.value
        #expect(s.slots.phase == .undone(4, problems: []) && !s.slots.canUndo)
        #expect(body.slots == before && s.looks[4].recipe?.filmSim == .realaAce)
    }

    /// Tint and shift arrive, the color setting that's out of sight stays, and it all comes back the same.
    @Test func blackAndWhiteAndBack() async throws {
        let body = FakeBody()
        let (_, s) = try await ready(body)
        let before = body.slots
        await put(Recipe(name: "Mono", filmSim: .acrosR, wbShiftR: 5), 3, s, RecipeExtras(monoWarmCool: 4, monoMagentaGreen: -2))
        #expect(problems(s) == [])
        #expect(s.looks[3].recipe?.wbShiftR == 5 && s.looks[3].extras == RecipeExtras(monoWarmCool: 4, monoMagentaGreen: -2))
        #expect(body.slots[3]?.props[FujiProp.color] == before[3]?.props[FujiProp.color])
        await s.slots.undo(session: s)?.value
        #expect(problems(s) == [] && body.slots == before)
    }

    @Test func saysWhatTheCameraDidDifferently() async throws {
        let body = FakeBody()
        let (_, s) = try await ready(body)
        body.change { $0.highestDR = 200; $0.refuse = [FujiProp.clarity]; $0.ignore = [FujiProp.highlight] }
        await put(harbour, 4, s)
        let p = try #require(problems(s))
        #expect(p.count == 3)
        #expect(p.contains { $0.hasPrefix("Dynamic Range is DR200 instead of DR400") })
        #expect(p.contains { $0.hasPrefix("Clarity is 0 instead of −2") })
        #expect(p.contains { $0.hasPrefix("Highlight is 0 instead of −1") })
        #expect(s.slots.canUndo)
    }

    /// The cable is pulled halfway: Cassini says so, and Undo works once the camera is back.
    @Test func pulledCableHalfway() async throws {
        let body = FakeBody()
        let (_, s) = try await ready(body)
        let before = body.slots
        body.change { $0.unplugAfter = 6 }
        await put(harbour, 4, s)
        #expect(failure(s)?.contains("C4 may be half written") == true)
        #expect(body.slots != before)
        body.change { $0.unplugAfter = nil }
        await connect(s)
        await s.slots.undo(session: s)?.value
        #expect(problems(s) == [] && body.slots == before)
    }

    @Test func unverifiedFirmwareIsNeverWritten() async throws {
        let body = FakeBody()
        body.change { $0.firmware = "1.99" }
        let (_, s) = try await ready(body)
        await put(harbour, 4, s)
        #expect(failure(s)?.contains("1.99") == true && !s.slots.canUndo && body.writes.isEmpty)
    }

    /// FujiKit writes to this one, Cassini doesn't.
    @Test func otherModelIsNeverWritten() async throws {
        let body = FakeBody()
        body.change { $0.model = "X-T4"; $0.firmware = "2.12" }
        let (_, s) = try await ready(body)
        await put(harbour, 4, s)
        #expect(failure(s)?.contains("X-T4") == true && !s.slots.canUndo && body.writes.isEmpty)
    }

    /// The camera stays on another slot than the one asked for: that one must not be overwritten.
    @Test func wrongSlotIsNeverWritten() async throws {
        let body = FakeBody()
        let (_, s) = try await ready(body)
        let before = body.slots
        body.change { $0.cursor = 2; $0.stuck = true }
        await put(harbour, 4, s)
        #expect(failure(s) != nil && !s.slots.canUndo)
        #expect(body.writes.isEmpty && body.slots == before)
    }

    /// What the camera holds now counts, not what was read when it was connected.
    @Test func undoPutsBackWhatWasReallyThere() async throws {
        let body = FakeBody()
        let (_, s) = try await ready(body)
        body.change { $0.slots[4]!.props[FujiProp.shadow] = PTPPack.i16(20) }
        let before = body.slots
        await put(harbour, 4, s)
        await s.slots.undo(session: s)?.value
        #expect(problems(s) == [] && body.slots == before)
    }

    /// Every value a recipe can have ends up in the slot as the recipe says.
    @Test func everyValueArrives() async throws {
        let body = FakeBody()
        let (_, s) = try await ready(body)
        func simple(_ r: Recipe) -> CameraRecipe { CameraRecipe(recipe: r) }
        var all = FilmSimulation.allCases.map { simple(Recipe(name: $0.rawValue, filmSim: $0, wbShiftR: 3)) }
        all += WhiteBalance.allCases.map { simple(Recipe(name: "WB", filmSim: .provia, whiteBalance: $0, kelvin: $0 == .kelvin ? 4300 : 0, wbShiftR: -9, wbShiftB: 9)) }
        all += [CameraRecipe(recipe: Recipe(name: "White", filmSim: .classicNeg, wbShiftR: 2, wbShiftB: -2), extras: RecipeExtras(whitePriority: true)),
                simple(Recipe(name: "Auto", filmSim: .classicNeg))]
        all += Grain.allCases.map { simple(Recipe(name: "Grain", filmSim: .provia, grain: $0)) }
        all += (-4...4).map { simple(Recipe(name: "Steps", filmSim: .provia, dynamicRange: .dr200, highlight: Double($0) / 2, shadow: Double($0 + 4) / 2, color: $0, sharpness: $0, noiseReduction: $0, clarity: $0)) }
        all += Effect.allCases.map { CameraRecipe(recipe: Recipe(name: "Skin", filmSim: .astia, colorChrome: $0, colorChromeFxBlue: $0), extras: RecipeExtras(smoothSkin: $0)) }
        all += [1, 2, 0].map { CameraRecipe(recipe: Recipe(name: "Priority", filmSim: .astia), extras: RecipeExtras(dRangePriority: $0)) }
        all += [-18, -1, 18, 0].map { CameraRecipe(recipe: Recipe(name: "Tint", filmSim: .acros), extras: RecipeExtras(monoWarmCool: $0, monoMagentaGreen: -$0)) }
        for c in all {
            await put(c.recipe, 7, s, c.extras)
            guard problems(s) != nil else { Issue.record("not saved: \(c)"); continue }
            #expect(problems(s) == [], "\(c)")
            var got = try #require(s.looks[7].content, "\(c)")
            var want = c
            (got.name, want.name) = ("", "")
            if c.recipe.filmSim.isMonochrome { (got.recipe.color, got.recipe.colorChrome, got.recipe.colorChromeFxBlue) = (0, .off, .off) }
            #expect(got == want)
        }
    }

    /// Changing one thing leaves the slot's other settings, and a name longer than Cassini would write.
    @Test func otherSettingsOfTheSlotStay() async throws {
        let body = FakeBody()
        body.change {
            $0.slots[3]!.props[FujiProp.smoothSkin] = PTPPack.u16(3)
            $0.slots[3]!.props[FujiProp.dRangePriority] = PTPPack.u16(1)
            $0.slots[3]!.name = PTPPack.string("A Name Of Twenty Chr")
        }
        let (_, s) = try await ready(body)
        let before = body.slots
        s.recipeEditor.show()
        s.recipeEditor.selection = "C3"
        #expect(s.recipeEditor.content?.extras == RecipeExtras(smoothSkin: .strong, dRangePriority: 1))
        s.recipeEditor.content?.recipe.clarity = 2
        s.slots.ask(3)
        await s.slots.confirm(session: s)?.value
        #expect(problems(s) == [])
        var want = before
        want[3]!.props[FujiProp.clarity] = PTPPack.i16(20)
        // With D Range Priority on, the camera doesn't tell the dynamic range behind it, so that one can't be kept.
        want[3]!.props[FujiProp.dynamicRange] = PTPPack.u16(100)
        #expect(body.slots == want)
        await s.slots.undo(session: s)?.value
        want[3]!.props[FujiProp.clarity] = before[3]!.props[FujiProp.clarity]
        #expect(problems(s) == [] && body.slots == want)
    }

    @Test func editingASlotOnThePage() async throws {
        let body = FakeBody()
        let (_, s) = try await ready(body)
        s.pick(slot: 3)
        s.recipeEditor.show(s.currentLook)
        #expect(s.recipeEditor.slot == 3 && !s.recipeEditor.isChanged)
        s.recipeEditor.content?.recipe.shadow = 2
        #expect(s.recipeEditor.onCamera[2].recipe?.shadow == 2 && s.looks[3].recipe?.shadow == 0.5)
        s.slots.ask(3)
        s.slots.dismiss()
        #expect(s.recipeEditor.isChanged && body.writes.isEmpty)
        s.slots.ask(3)
        await s.slots.confirm(session: s)?.value
        #expect(problems(s) == [] && !s.recipeEditor.hasUnsaved && s.savedRecipes.isEmpty)
        #expect(s.recipeEditor.content?.recipe.shadow == 2)
        // The photo keeps the version it had.
        #expect(s.currentLook.recipe?.shadow == 0.5 && s.lookHasChanged)
        // Undo gives the changes back, not uploaded.
        await s.slots.undo(session: s)?.value
        #expect(s.cameraSlots[2].recipe?.shadow == 0.5 && s.recipeEditor.content?.recipe.shadow == 2 && s.recipeEditor.isChanged)
    }

    @Test func aPhotosChangesCanGoToItsSlot() async throws {
        let body = FakeBody()
        let (_, s) = try await ready(body)
        s.pick(slot: 3)
        s.recipeEditor.update(slot: 3, from: s.currentLook, Adjustments(exposure: 1, shadow: 2))
        #expect(s.recipeEditor.isShown && s.recipeEditor.slot == 3 && s.recipeEditor.isChanged)
        #expect(s.recipeEditor.content?.recipe.shadow == 2 && s.recipeEditor.leftOut["C3"] == ["Exposure"] && body.writes.isEmpty)
    }

    /// The camera goes away while you're editing: C1–C7 and your changes stay on the page, and nothing is uploaded.
    @Test func editingWithoutTheCamera() async throws {
        let body = FakeBody()
        let (_, s) = try await ready(body)
        s.recipeEditor.show()
        s.recipeEditor.selection = "C2"
        s.recipeEditor.content?.recipe.sharpness = -2
        s.pretend(.noCamera)
        #expect(s.recipeEditor.onCamera.count == 7 && s.recipeEditor.content?.recipe.sharpness == -2 && !s.canSaveToCamera)
        s.slots.ask(2)
        await s.slots.confirm(session: s)?.value
        #expect(failure(s)?.hasPrefix("Nothing was uploaded") == true && body.writes.isEmpty && s.recipeEditor.isChanged)
    }
}
