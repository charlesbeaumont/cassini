import FujiKit
import Foundation
import Testing
@testable import Cassini

@MainActor
struct EditingTests {
    let day = "2026-12-01"
    let id = "2026-12-01/DSCF0001"

    func ready(_ engine: FakeEngine) async throws -> (Library, DevelopSession) {
        let lib = try Library()
        try lib.shoot(day, "DSCF0001")
        let s = lib.session(engine)
        await connect(s)
        s.select(id)
        return (lib, s)
    }

    @Test func keepReplacesTheCameraJPEGInPlace() async throws {
        let (lib, s) = try await ready(FakeEngine())
        let before = try lib.data("\(day)/DSCF0001.JPG")
        s.pick(slot: 3)
        s.keep()
        await until("rendered") { s.fullPending == 0 && s.isFinished(s.current!) }
        #expect(try lib.data("\(day)/DSCF0001.JPG") != before)
        #expect(lib.trashed() == ["DSCF0001.JPG"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: lib.url(day).path).sorted() == ["DSCF0001.JPG", "DSCF0001.RAF"])
    }

    @Test func changeDuringARenderIsNotLost() async throws {
        let engine = FakeEngine()
        let (_, s) = try await ready(engine)
        await engine.set(delay: .milliseconds(150))
        s.pick(slot: 3)
        s.keep()
        try await Task.sleep(for: .milliseconds(60))
        s.nudgeExposure(2)
        await until("rendered again") { s.fullPending == 0 && s.isFinished(s.current!) }
        let last = await engine.full.last
        #expect(abs((last?.exposure ?? 0) - 2.0 / 3) < 0.01)
        #expect(s.store.record(for: s.current!)?.rendered?.adjustments == s.draft.adjustments)
    }

    @Test func resetWithoutACameraKeepsTheLook() async throws {
        let (lib, s) = try await ready(FakeEngine())
        s.pick(slot: 3)
        s.nudgeExposure(1)
        let offline = lib.session()
        offline.select(id)
        offline.resetAdjustments()
        offline.pick(slot: 5)
        #expect(offline.currentLook.slot == 3)
        #expect(offline.draft.adjustments.exposure > 0)
        #expect(offline.currentLook.recipe == SimulatedEngine.slots[2])
    }

    @Test func savedRecipeWinsOverAChangedSlot() async throws {
        let engine = FakeEngine()
        let (_, s) = try await ready(engine)
        s.pick(slot: 3)
        await engine.set(recipe: SimulatedEngine.slots[4], slot: 3)
        await connect(s)
        #expect(s.currentLook.recipe == SimulatedEngine.slots[2])
        s.pick(slot: 3)
        #expect(s.currentLook.recipe == SimulatedEngine.slots[4])
    }

    @Test func panelShowsThePhotosLookWithoutACamera() async throws {
        let (lib, s) = try await ready(FakeEngine())
        s.pick(slot: 3)
        let offline = lib.session()
        offline.select(id)
        #expect(offline.listedLooks.map(\.slot) == [0, 3])
        #expect(offline.listedLooks.last?.recipe == SimulatedEngine.slots[2])
        #expect(!offline.lookHasChanged)
    }

    @Test func panelSaysWhenTheSlotHasChanged() async throws {
        let engine = FakeEngine()
        let (_, s) = try await ready(engine)
        s.pick(slot: 3)
        #expect(!s.lookHasChanged)
        await engine.set(recipe: SimulatedEngine.slots[4], slot: 3)
        await connect(s)
        #expect(s.lookHasChanged)
        s.pick(slot: 3)
        #expect(!s.lookHasChanged)
    }

    /// Every setting counts once on the Adjust tab. Fails when a setting is added and not counted.
    @Test func everyChangedSettingIsCounted() {
        #expect(Adjustments(exposure: 1).overrideCount == 0)
        let all = Adjustments(exposure: 1, filmSim: .velvia, grain: .off, colorChrome: .off, colorChromeFxBlue: .off, smoothSkin: .off,
                              dynamicRange: .dr100, dRangePriority: 1, highlight: 1, shadow: 1, whiteBalance: .asShot, kelvin: 5000,
                              wbShiftR: 1, wbShiftB: 1, color: 1, monoWarmCool: 1, monoMagentaGreen: 1, sharpness: 1, noiseReduction: 1, clarity: 1)
        #expect(all.overrideCount == Mirror(reflecting: all).children.count - 1)
    }

    @Test func unreadableSlotIsRefused() async throws {
        let (_, s) = try await ready(FakeEngine(recipes: [nil] + SimulatedEngine.slots.dropFirst().map(Optional.some)))
        s.pick(slot: 1)
        #expect(s.currentLook.slot == 0)
        #expect(s.previewError != nil)
    }

    @Test func backToAsShotRestoresTheCameraJPEG() async throws {
        let (lib, s) = try await ready(FakeEngine())
        let before = try lib.data("\(day)/DSCF0001.JPG")
        s.pick(slot: 3)
        s.keep()
        await until("rendered") { s.fullPending == 0 && s.isFinished(s.current!) }
        s.pick(slot: 0)
        #expect(try lib.data("\(day)/DSCF0001.JPG") == before)
        #expect(lib.trashed().isEmpty)
        #expect(s.isFinished(s.current!))
    }

    @Test func keptOfflineRendersOnceTheCameraIsBack() async throws {
        let engine = FakeEngine()
        let (lib, s) = try await ready(engine)
        s.pick(slot: 2)
        let offline = lib.session(engine)
        offline.select(id)
        offline.keep()
        #expect(!offline.isFinished(offline.current!))
        await connect(offline)
        await until("rendered") { offline.fullPending == 0 && offline.isFinished(offline.current!) }
    }

    @Test func cameraCommandsNeverOverlap() async throws {
        let engine = FakeEngine(delay: .milliseconds(30))
        let (_, s) = try await ready(engine)
        s.pick(slot: 1); s.keep(); s.pick(slot: 2); s.nudgeExposure(1)
        try await Task.sleep(for: .milliseconds(10))
        s.connect(); s.connect()
        await connect(s)
        await until("rendered") { s.fullPending == 0 && s.isFinished(s.current!) }
        #expect(await !engine.overlapped)
    }
}
