import FujiKit
import Foundation
import Testing
@testable import Cassini

@MainActor
struct CameraTests {
    let day = "2026-12-01"

    func ready(_ mode: FakeCamera.Mode = .develop, plugged: Bool = true) async throws -> (Library, DevelopSession, FakeCamera) {
        let lib = try Library()
        for n in 1...3 { try lib.shoot(day, "DSCF000\(n)") }
        let cam = FakeCamera()
        await cam.set(mode: mode)
        let s = lib.session(camera: cam)
        if plugged { cam.fakeLink.plugIn() }
        return (lib, s, cam)
    }

    @Test func switchingOnLaterIsNoticed() async throws {
        let (_, s, cam) = try await ready(plugged: false)
        #expect(s.connection == .noCamera)
        cam.fakeLink.plugIn()
        await until("ready") { s.connection == .connected(kind: "camera") }
        #expect(s.looks.count == 8)
    }

    @Test func everyModeChangeIsNoticed() async throws {
        let (_, s, cam) = try await ready(.card)
        await until("card reader") { s.connection == .cardReader }
        for _ in 1...3 {
            await cam.turn(to: .develop)
            await until("ready") { s.connection == .connected(kind: "camera") }
            await cam.turn(to: .card)
            await until("card reader") { s.connection == .cardReader }
            #expect(s.looks.count == 1)
        }
        await cam.turn(to: .webcam)
        await until("webcam") { s.connection == .otherMode("Webcam") }
    }

    @Test func unpluggingShowsAtOnce() async throws {
        let (_, s, cam) = try await ready()
        await until("ready") { s.engineKind != nil }
        cam.fakeLink.pull()
        #expect(s.connection == .noCamera)
        #expect(s.engineKind == nil)
    }

    @Test func pulledDuringARenderFinishesAfterwards() async throws {
        let (_, s, cam) = try await ready()
        await until("ready") { s.engineKind != nil }
        await cam.set(delay: .milliseconds(80))
        s.select("\(day)/DSCF0001"); s.pick(slot: 2); s.keep()
        let kept = s.photos[0]
        try await Task.sleep(for: .milliseconds(30))
        cam.fakeLink.pull()
        await until("queue empty") { s.fullPending == 0 }
        #expect(!s.isFinished(kept))
        #expect(s.entry(of: kept)?.error == nil)
        cam.fakeLink.plugIn()
        await until("rendered") { s.isFinished(kept) }
        #expect(await !cam.overlapped)
    }

    @Test func silentCameraIsLeftAloneUntilPowerCycled() async throws {
        let (_, s, cam) = try await ready(.silent, plugged: false)
        s.fastRetries()
        cam.fakeLink.plugIn()
        await until("not responding") { s.connection == .notResponding }
        let asked = await cam.checks
        try await Task.sleep(for: .milliseconds(100))
        #expect(await cam.checks == asked)
        await cam.turn(to: .develop)
        await until("ready") { s.engineKind != nil }
    }

    @Test func hungRenderStopsEverythingUntilPowerCycled() async throws {
        let (_, s, cam) = try await ready()
        await until("ready") { s.engineKind != nil }
        await cam.set(renderFailure: RawConvError.wedged("rendering"))
        s.select("\(day)/DSCF0001"); s.pick(slot: 2); s.keep()
        await until("not responding") { s.connection == .notResponding }
        let kept = s.photos[0]
        await cam.set(renderFailure: nil)
        await cam.turn(to: .develop)
        await until("rendered") { s.isFinished(kept) }
    }

    @Test func unclearAnswerIsRetriedWithoutFlicker() async throws {
        let (_, s, cam) = try await ready(.confused, plugged: false)
        s.fastRetries()
        cam.fakeLink.plugIn()
        await until("failed") { if case .failed = s.connection { true } else { false } }
        for _ in 1...20 {
            #expect(s.connection != .checking)
            try await Task.sleep(for: .milliseconds(3))
        }
        await cam.set(mode: .develop)  // no USB event this time
        await until("ready") { s.engineKind != nil }
    }

    @Test func cardReaderIsAskedOnlyOnce() async throws {
        let (_, s, cam) = try await ready(.card, plugged: false)
        s.fastRetries()
        cam.fakeLink.plugIn()
        await until("card reader") { s.connection == .cardReader }
        try await Task.sleep(for: .milliseconds(60))
        #expect(await cam.checks == 1)
        // The reconnect button still looks again.
        await cam.set(mode: .develop)
        s.connect()
        await until("ready") { s.engineKind != nil }
    }

    @Test func importWaitsForTheCardAndThenForRawConversion() async throws {
        let (_, s, cam) = try await ready()
        await until("ready") { s.engineKind != nil }
        cam.card.items = FakeCard.shot("DSCF0101", "2026-12-05T10:00:00") + FakeCard.shot("DSCF0102", "2026-12-05T11:00:00")
        s.startImport()
        s.importer.confirm(session: s)
        #expect(s.importer.phase == .waitingForCard)
        await cam.turn(to: .card)
        await until("imported") { if case .waitingForDevelopMode(let r) = s.importer.phase { r.photos == 2 } else { false } }
        await until("camera is back") { s.connection == .cardReader }
        await cam.turn(to: .develop)
        await until("card closes") { s.importer.phase == .idle }
        #expect(s.engineKind == "camera")
        #expect(await !cam.overlapped)
    }

    @Test func cancelledImportDoesNotStartLater() async throws {
        let (_, s, cam) = try await ready()
        await until("ready") { s.engineKind != nil }
        s.startImport()
        s.importer.confirm(session: s)
        s.importer.dismiss()
        await cam.turn(to: .card)
        await until("card reader") { s.connection == .cardReader }
        #expect(s.importer.phase == .idle)
    }
}
