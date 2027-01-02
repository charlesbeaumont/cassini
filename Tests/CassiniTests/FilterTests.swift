import Foundation
import Testing
@testable import Cassini

/// All, To Decide, Kept and Rejected under the film strip.
@MainActor
struct FilterTests {
    let day = "2026-12-01"

    /// Six photos: 1 and 4 to decide, 2, 3 and 5 kept, 6 rejected.
    func ready(_ engine: FakeEngine? = nil) async throws -> (Library, DevelopSession) {
        let lib = try Library()
        for n in 1...6 { try lib.shoot(day, "DSCF000\(n)") }
        let s = lib.session(engine)
        if engine != nil { await connect(s) }
        for n in [2, 3, 5] { s.select(id(n)); s.keep() }
        s.select(id(6))
        s.reject()
        s.select(id(1))
        return (lib, s)
    }
    func id(_ n: Int) -> String { "\(day)/DSCF000\(n)" }
    func shown(_ s: DevelopSession) -> [Int] { s.shownPhotos.map { Int($0.stem.suffix(1))! } }
    func now(_ s: DevelopSession) -> Int? { s.current.map { Int($0.stem.suffix(1))! } }
    func status(_ n: Int, _ s: DevelopSession) -> ReviewStatus { s.status(of: s.photos.first { $0.id == id(n) }!) }

    @Test func eachFilterShowsItsPhotos() async throws {
        let (_, s) = try await ready()
        #expect(shown(s) == [1, 2, 3, 4, 5, 6])
        s.setFilter(.undecided)
        #expect(shown(s) == [1, 4] && now(s) == 1)
        s.setFilter(.kept)
        #expect(shown(s) == [2, 3, 5] && now(s) == 2)
        s.step(1); s.step(1)
        #expect(now(s) == 5)
        s.step(1)
        #expect(now(s) == 5)
        s.setFilter(.rejected)
        #expect(shown(s) == [6] && now(s) == 6)
        // The photo you're on stays when it's still shown.
        s.setFilter(.all)
        #expect(now(s) == 6)
    }

    @Test func choicesGoOnAndOff() async throws {
        let (_, s) = try await ready()
        s.toggleFilter(.kept)
        #expect(s.filter == .kept && shown(s) == [2, 3, 5] && !s.filter.isOn(.all))
        s.toggleFilter(.undecided)
        #expect(shown(s) == [1, 2, 3, 4, 5] && now(s) == 2 && s.filter.isOn(.kept) && s.filter.isOn(.undecided))
        s.toggleFilter(.rejected)
        #expect(shown(s) == [1, 2, 3, 4, 5, 6] && !s.filter.isOn(.all))
        s.toggleFilter(.all)
        #expect(s.filter == .all && s.filter.isOn(.all) && !s.filter.isOn(.kept))
        // All stays on when it's clicked again, and comes back when the last choice goes off.
        s.toggleFilter(.all)
        #expect(s.filter == .all)
        s.toggleFilter(.rejected)
        s.toggleFilter(.rejected)
        #expect(s.filter == .all && now(s) == 6)
    }

    /// Kept photos next to the ones still to decide: decide as usual, and never end up on nothing while photos are shown.
    @Test func decidingWithKeptPhotosInView() async throws {
        let (_, s) = try await ready()
        s.toggleFilter(.undecided)
        s.toggleFilter(.kept)
        #expect(now(s) == 1)
        s.keep()
        #expect(now(s) == 4 && shown(s) == [1, 2, 3, 4, 5])
        // The last one to decide leaves the strip: on to the photo after it.
        s.reject()
        #expect(now(s) == 5 && shown(s) == [1, 2, 3, 5])
        s.undo()
        #expect(now(s) == 4 && status(4, s) == .pending)
        // A kept photo goes back to To Decide and is still shown, so you stay on it.
        s.select(id(2))
        s.undoDecision()
        #expect(now(s) == 2 && status(2, s) == .pending && shown(s) == [1, 2, 3, 4, 5])
    }

    @Test func reviewingKeptAndRejectedTogether() async throws {
        let (_, s) = try await ready()
        s.toggleFilter(.kept)
        s.toggleFilter(.rejected)
        #expect(shown(s) == [2, 3, 5, 6] && now(s) == 2)
        s.reject()
        #expect(now(s) == 3 && shown(s) == [2, 3, 5, 6])
        s.undoDecision()
        #expect(now(s) == 5 && shown(s) == [2, 5, 6])
        for p in s.shownPhotos { s.store.update(p) { $0.status = .sent } }
        s.toggleFilter(.undecided)
        #expect(shown(s) == [1, 3, 4])
    }

    @Test func reviewingKeptPhotosStaysWithThem() async throws {
        let (_, s) = try await ready()
        s.setFilter(.kept)
        s.keep()
        #expect(now(s) == 3)
        s.reject()
        #expect(shown(s) == [2, 5] && now(s) == 5 && status(3, s) == .rejected)
        s.keep()
        #expect(now(s) == 5 && status(5, s) == .kept)
        s.reject()
        #expect(now(s) == 2)
        s.reject()
        #expect(shown(s).isEmpty && now(s) == nil && s.preview == nil)
        // Nothing selected, so nothing to decide on.
        s.keep(); s.reject(); s.undoDecision(); s.step(1)
        #expect(s.tally(day).rejected == 4 && s.tally(day).pending == 2)
    }

    @Test func undoBringsBackAPhotoThatLeftTheList() async throws {
        let (_, s) = try await ready()
        s.setFilter(.kept)
        s.step(1)
        let decided = s.store.record(for: s.current!)?.decidedAt
        s.reject()
        s.undo()
        #expect(now(s) == 3 && status(3, s) == .kept && shown(s) == [2, 3, 5])
        #expect(s.store.record(for: s.current!)?.decidedAt == decided)
        // Also the only one left.
        for _ in 1...3 { s.reject() }
        #expect(now(s) == nil)
        s.undo()
        #expect(shown(s).count == 1 && now(s) == shown(s).first)
    }

    /// U is about the photo you're on once you've moved, and ⏎ on a kept photo is no decision to take back.
    @Test func undoIsAboutThisPhotoOtherwise() async throws {
        let (_, s) = try await ready()
        s.setFilter(.kept)
        s.keep()
        s.undo()
        #expect(status(2, s) == .kept && status(3, s) == .pending && now(s) == 5)
        s.reject()
        #expect(now(s) == 2)
        s.setFilter(.all)
        s.select(id(6))
        s.undo()
        #expect(status(6, s) == .pending && status(5, s) == .rejected && now(s) == 6)
    }

    @Test func undoRightAfterADecisionInAll() async throws {
        let (_, s) = try await ready()
        s.reject()
        #expect(now(s) == 4)
        s.undo()
        #expect(now(s) == 1 && status(1, s) == .pending && status(4, s) == .pending)
    }

    @Test func decidingEverythingEmptiesToDecide() async throws {
        let (_, s) = try await ready()
        s.setFilter(.undecided)
        s.step(1)
        s.keep()
        #expect(shown(s) == [1] && now(s) == 1)
        s.keep()
        #expect(shown(s).isEmpty && now(s) == nil && s.filter == .undecided)
        s.setFilter(.kept)
        #expect(shown(s) == [1, 2, 3, 4, 5] && now(s) == 1)
    }

    /// Last changes while reviewing: the photo stays kept and gets its new JPEG.
    @Test func changesToAKeptPhotoAreRenderedAgain() async throws {
        let engine = FakeEngine()
        let (_, s) = try await ready(engine)
        s.setFilter(.kept)
        s.pick(slot: 3)
        s.nudgeExposure(1)
        await until("rendered") { s.fullPending == 0 && s.isFinished(s.current!) }
        #expect(now(s) == 2 && status(2, s) == .kept && shown(s) == [2, 3, 5])
        #expect(s.store.record(for: s.current!)?.rendered?.adjustments.exposure ?? 0 > 0.3)
        s.reject()
        s.undo()
        #expect(status(2, s) == .kept && s.isFinished(s.current!))
    }

    @Test func anotherDayOrAnImportShowsEverythingAgain() async throws {
        let (lib, s) = try await ready()
        try lib.shoot("2026-12-02", "DSCF0007")
        s.setFilter(.kept)
        s.step(1)
        s.rescan()
        #expect(s.filter == .kept && now(s) == 3)
        s.focus(on: s.photos.first { $0.id == id(4) })
        #expect(s.filter == .all && now(s) == 4)
        s.setFilter(.kept)
        s.day = "2026-12-02"
        #expect(s.filter == .all && now(s) == 7)
        // All days at once.
        s.day = DevelopSession.allPhotos
        s.setFilter(.undecided)
        #expect(Set(shown(s)) == [1, 4, 7])
    }

    /// Once they're in Photos there's nothing left to review.
    @Test func sentPhotosAreOnlyUnderAll() async throws {
        let (_, s) = try await ready()
        s.setFilter(.kept)
        for p in s.shownPhotos { s.store.update(p) { $0.status = .sent } }
        s.rescan()
        #expect(s.filter == .all && shown(s).count == 6)
        s.setFilter(.kept)
        #expect(shown(s).isEmpty)
    }
}
