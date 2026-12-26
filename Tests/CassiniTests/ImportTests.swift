import FujiKit
import Foundation
import Testing
@testable import Cassini

@MainActor
struct ImportTests {
    func names(_ c: FakeCard) -> [String] { c.fetched.sorted() }

    @Test func countsPhotosNotFilesAndSkipsKnownOnes() async throws {
        let lib = try Library()
        let s = lib.session()
        let card = FakeCard(FakeCard.shot("DSCF0001", "2026-12-01T10:00:00") + FakeCard.shot("DSCF0002", "2026-12-01T11:00:00"))
        let first = try await s.importer.run(card, session: s, after: nil)
        #expect(first?.photos == 2)
        #expect(first?.isComplete == true)
        #expect(!lib.exists("2026-12-01/manifest.json"))
        #expect(s.photos.count == 2)
        let again = FakeCard(card.items)
        let second = try await s.importer.run(again, session: s, after: nil)
        #expect(again.fetched.isEmpty)
        #expect(second?.known == 2)
        #expect(second?.photos == 0)
    }

    @Test func knownRAWMeansItsJPEGIsNotFetchedAgain() async throws {
        let lib = try Library()
        let s = lib.session()
        let items = FakeCard.shot("DSCF0001", "2026-12-01T10:00:00")
        _ = try await s.importer.run(FakeCard(items), session: s, after: nil)
        // The JPEG on disk is something else now, or gone.
        try FileManager.default.removeItem(at: lib.url("2026-12-01/DSCF0001.JPG"))
        s.rescan()
        let card = FakeCard(items)
        _ = try await s.importer.run(card, session: s, after: nil)
        #expect(card.fetched.isEmpty)
    }

    @Test func reusedNumberIsANewPhoto() async throws {
        let lib = try Library()
        let s = lib.session()
        _ = try await s.importer.run(FakeCard(FakeCard.shot("DSCF0001", "2026-12-01T10:00:00")), session: s, after: nil)
        let card = FakeCard(FakeCard.shot("DSCF0001", "2027-06-01T10:00:00"))
        _ = try await s.importer.run(card, session: s, after: s.store.importIndex(photos: s.photos).completeThrough)
        #expect(names(card) == ["DSCF0001.JPG", "DSCF0001.RAF"])
    }

    @Test func jpegOnlyShotsCountByThemselves() async throws {
        let lib = try Library()
        let s = lib.session()
        let items = FakeCard.shot("DSCF0001", "2026-12-01T10:00:00", raw: false)
        #expect(try await s.importer.run(FakeCard(items), session: s, after: nil)?.photos == 1)
        let card = FakeCard(items)
        _ = try await s.importer.run(card, session: s, after: nil)
        #expect(card.fetched.isEmpty)
    }

    @Test func interruptedImportIsContinued() async throws {
        let lib = try Library()
        let s = lib.session()
        let items = (1...4).flatMap { FakeCard.shot("DSCF000\($0)", "2026-12-01T1\($0):00:00") }
        let broken = FakeCard(items)
        broken.breakAt = "DSCF0002.RAF"  // newest first: 4 and 3 arrive, then the cable goes
        let first = try await s.importer.run(broken, session: s, after: nil)
        #expect(first?.interrupted == true)
        #expect(first?.photos == 2)
        #expect(first?.missing == 2)
        let mark = s.store.importIndex(photos: s.photos).completeThrough
        #expect(mark == nil)
        let card = FakeCard(items)
        let rest = try await s.importer.run(card, session: s, after: mark)
        #expect(rest?.isComplete == true)
        #expect(names(card) == ["DSCF0001.JPG", "DSCF0001.RAF", "DSCF0002.JPG", "DSCF0002.RAF"])
        #expect(s.store.importIndex(photos: s.photos).completeThrough == CaptureTime.parseISO("2026-12-01T14:00:00"))
    }

    @Test func failedFileIsReportedAndTriedAgain() async throws {
        let lib = try Library()
        let s = lib.session()
        let items = FakeCard.shot("DSCF0001", "2026-12-01T10:00:00") + FakeCard.shot("DSCF0002", "2026-12-01T11:00:00")
        let card = FakeCard(items)
        card.bad = ["DSCF0001.RAF"]
        let r = try await s.importer.run(card, session: s, after: nil)
        #expect(r?.failures == ["DSCF0001.RAF"])
        #expect(r?.photos == 1)
        #expect(r?.isComplete == false)
        let next = FakeCard(items)
        _ = try await s.importer.run(next, session: s, after: s.store.importIndex(photos: s.photos).completeThrough)
        #expect(next.fetched == ["DSCF0001.RAF"])
    }

    @Test func olderUnknownPhotosAreCountedNotHidden() async throws {
        let lib = try Library()
        let s = lib.session()
        _ = try await s.importer.run(FakeCard(FakeCard.shot("DSCF0005", "2026-12-05T10:00:00")), session: s, after: nil)
        let card = FakeCard(FakeCard.shot("DSCF0001", "2026-12-01T10:00:00") + FakeCard.shot("DSCF0005", "2026-12-05T10:00:00"))
        let r = try await s.importer.run(card, session: s, after: s.store.importIndex(photos: s.photos).completeThrough)
        #expect(r?.older == 1)
        #expect(card.fetched.isEmpty)
    }

    func bigCard(_ range: ClosedRange<Int>) -> [ImportItem] {
        range.flatMap { n in FakeCard.shot(String(format: "DSCF%04d", n), String(format: "2026-12-%02dT%02d:%02d:00", 1 + n / 100, (n % 100) / 6, (n % 100 % 6) * 10)) }
    }

    @Test func fullCardIsNotReadAgain() async throws {
        let lib = try Library()
        let s = lib.session()
        _ = try await s.importer.run(FakeCard(bigCard(1...300)), session: s, after: nil)
        let card = FakeCard(bigCard(1...305))
        let r = try await s.importer.run(card, session: s, after: s.store.importIndex(photos: s.photos).completeThrough)
        #expect(r?.photos == 5)
        #expect(card.described <= 60)
        #expect(s.store.importIndex(photos: s.photos).completeThrough == bigCard(305...305)[0].captured)
    }

    @Test func aCounterThatStartedOverReadsTheWholeCard() async throws {
        let lib = try Library()
        let s = lib.session()
        _ = try await s.importer.run(FakeCard(bigCard(1...100)), session: s, after: nil)
        // The new photos have low numbers, and the camera lists them first, as if they were the oldest.
        let new = (1...2).flatMap { FakeCard.shot("DSCF000\($0)", "2027-03-0\($0)T10:00:00") }
        let card = FakeCard(new + bigCard(1...100))
        let r = try await s.importer.run(card, session: s, after: s.store.importIndex(photos: s.photos).completeThrough)
        #expect(r?.photos == 2)
        #expect(card.described == 204)
    }

    @Test func partlyReadCardForgetsNothing() async throws {
        let lib = try Library()
        let s = lib.session()
        _ = try await s.importer.run(FakeCard(bigCard(1...100)), session: s, after: nil)
        for e in ["RAF", "JPG"] { try FileManager.default.removeItem(at: lib.url("2026-12-01/DSCF0001.\(e)")) }
        s.store.reconcile(with: PhotoScanner.scan(lib.root), now: Date(timeIntervalSince1970: 1_800_000_000))
        s.store.reconcile(with: PhotoScanner.scan(lib.root), now: Date(timeIntervalSince1970: 1_900_000_000))
        #expect(s.store.memory.removed.count == 1)
        _ = try await s.importer.run(FakeCard(bigCard(1...101)), session: s, after: s.store.importIndex(photos: s.photos).completeThrough)
        #expect(s.store.memory.removed.count == 1)
    }
}
