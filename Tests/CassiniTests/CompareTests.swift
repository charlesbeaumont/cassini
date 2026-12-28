import AppKit
import Foundation
import Testing
@testable import Cassini

/// Space: before and after.
@MainActor
struct CompareTests {
    let day = "2026-12-01"

    func ready() async throws -> (Library, DevelopSession) {
        let lib = try Library()
        for n in 1...2 { try lib.shoot(day, "DSCF000\(n)") }
        let s = lib.session(FakeEngine())
        await connect(s)
        s.select("\(day)/DSCF0001")
        return (lib, s)
    }

    func tapSpace(_ s: DevelopSession) { s.compareKey(down: true, at: 1); s.compareKey(down: false, at: 1.1) }

    /// The gray of the photo on screen.
    func gray(_ s: DevelopSession) -> Int? {
        s.shownImage?.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap { NSBitmapImageRep(cgImage: $0).colorAt(x: 8, y: 8) }
            .map { Int(($0.usingColorSpace(.genericGray)!.whiteComponent * 255).rounded()) }
    }

    @Test func spaceSwitchesAndHoldingItOnlyLooks() async throws {
        let (_, s) = try await ready()
        s.compareKey(down: true, at: 0)
        #expect(!s.canCompare && !s.showsBefore)  // nothing changed yet
        s.compareKey(down: false, at: 0.1)
        s.pick(slot: 3)
        await until("comparable") { s.canCompare }
        let mine = gray(s)

        s.compareKey(down: true, at: 10); s.compareKey(down: false, at: 10.1)
        #expect(s.showsBefore && gray(s) != mine)
        s.compareKey(down: true, at: 11); s.compareKey(down: false, at: 11.1)
        #expect(!s.showsBefore && gray(s) == mine)

        s.compareKey(down: true, at: 12)
        #expect(s.showsBefore)
        s.compareKey(down: false, at: 13)
        #expect(!s.showsBefore)
    }

    /// Before never hides what you just did.
    @Test func changesAndOtherPhotosShowYours() async throws {
        let (_, s) = try await ready()
        s.pick(slot: 3)
        await until("comparable") { s.canCompare }
        tapSpace(s)
        s.nudgeExposure(1)
        #expect(!s.showsBefore)
        await until("rendered") { !s.isRendering }
        tapSpace(s)
        s.step(1)
        #expect(!s.showsBefore && !s.canCompare)
        s.step(-1)
        await until("comparable again") { s.canCompare }
        #expect(!s.showsBefore)
    }

    /// The camera's JPEG has been replaced by the final one, and the camera is gone.
    @Test func keptPhotoWithoutACamera() async throws {
        let (lib, s) = try await ready()
        s.pick(slot: 3)
        s.keep()
        await until("rendered") { s.fullPending == 0 }
        let offline = lib.session()
        offline.select("\(day)/DSCF0001")
        await until("comparable") { offline.canCompare }
        let mine = gray(offline)
        tapSpace(offline)
        #expect(gray(offline) != mine)
    }
}
