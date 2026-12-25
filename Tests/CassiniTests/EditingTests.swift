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
        offline.draft = Draft(slot: 5)
        #expect(offline.draft.slot == 3)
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

    @Test func unreadableSlotIsRefused() async throws {
        let (_, s) = try await ready(FakeEngine(recipes: [nil] + SimulatedEngine.slots.dropFirst().map(Optional.some)))
        s.pick(slot: 1)
        #expect(s.draft.slot == 0)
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
        await s.releaseCamera()
        await connect(s)
        await until("rendered") { s.fullPending == 0 && s.isFinished(s.current!) }
        #expect(await !engine.overlapped)
    }

    @Test func lostCameraIsNoticedAndRenderIsRetried() async throws {
        let engine = FakeEngine()
        let (_, s) = try await ready(engine)
        await engine.fail(CameraError.disconnected("unplugged"))
        s.pick(slot: 1)
        s.keep()
        await until("noticed") { if case .failed = s.connection { true } else { false } }
        await engine.fail(nil)
        await connect(s)
        await until("rendered") { s.fullPending == 0 && s.isFinished(s.current!) }
    }
}
