import FujiKit
import Foundation
import Testing
@testable import Cassini

@MainActor
struct StoreTests {
    let day = "2026-12-01"
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func days(_ n: Double) -> Date { start.addingTimeInterval(n * 86_400) }

    @Test func recordsOfRemovedPhotosAreCleanedUp() async throws {
        let lib = try Library()
        let s = lib.session()
        let items = FakeCard.shot("DSCF0001", "2026-12-01T10:00:00") + FakeCard.shot("DSCF0002", "2026-12-01T11:00:00")
        _ = try await s.importer.run(FakeCard(items), session: s, after: nil)
        for e in ["RAF", "JPG"] { try FileManager.default.removeItem(at: lib.url("\(day)/DSCF0001.\(e)")) }
        let left = PhotoScanner.scan(lib.root)

        s.store.reconcile(with: left, now: start)
        s.store.reconcile(with: left, now: days(29))
        #expect(s.store.days[day]?.photos["DSCF0001"] != nil)
        s.store.reconcile(with: left, now: days(31))
        #expect(s.store.days[day]?.photos.keys.sorted() == ["DSCF0002"])
        #expect(s.store.memory.removed.map(\.name) == ["DSCF0001"])

        // Still on the card: not imported again.
        let card = FakeCard(items)
        _ = try await s.importer.run(card, session: s, after: nil)
        #expect(card.fetched.isEmpty)
        #expect(s.store.memory.removed.count == 1)
        // Card formatted: nothing left to remember.
        _ = try await s.importer.run(FakeCard(FakeCard.shot("DSCF0009", "2026-12-09T10:00:00")), session: s, after: nil)
        #expect(s.store.memory.removed.isEmpty)
    }

    @Test func puttingAPhotoBackKeepsItsSettings() throws {
        let lib = try Library()
        try lib.shoot(day, "DSCF0001"); try lib.shoot(day, "DSCF0002")
        let s = lib.session()
        let all = s.photos
        s.store.update(all[0]) { $0.look = "C3"; $0.status = .kept }
        s.store.reconcile(with: [all[1]], now: start)
        s.store.reconcile(with: all, now: days(5))
        s.store.reconcile(with: all, now: days(90))
        #expect(s.store.record(for: all[0])?.look == "C3")
        #expect(s.store.record(for: all[0])?.missingSince == nil)
    }

    @Test func emptyLibraryForgetsNothing() throws {
        let lib = try Library()
        try lib.shoot(day, "DSCF0001")
        let s = lib.session()
        s.store.update(s.photos[0]) { $0.look = "C3" }
        s.store.reconcile(with: [], now: start)
        s.store.reconcile(with: [], now: days(90))
        #expect(s.store.days[day]?.photos.count == 1)
    }

    @Test func damagedRecordsAreSetAside() throws {
        let lib = try Library()
        try lib.shoot(day, "DSCF0001")
        try lib.write(".cassini/Days/\(day).json", Data("{ broken".utf8))
        let s = lib.session()
        #expect(s.banner != nil)
        s.store.update(s.photos[0]) { $0.status = .kept }
        let files = try FileManager.default.contentsOfDirectory(atPath: lib.support.appendingPathComponent("Days").path)
        #expect(files.contains { $0.contains(".damaged-") })
        #expect(files.contains("\(day).json"))
    }

    @Test func failedSaveIsReportedAndSurvivesAReload() throws {
        let lib = try Library()
        try lib.shoot(day, "DSCF0001")
        let s = lib.session()
        let dir = lib.support.appendingPathComponent("Days")
        try? FileManager.default.removeItem(at: dir)
        try Data().write(to: dir)  // a file where the folder should be
        let saved = s.store.update(s.photos[0]) { $0.status = .kept }
        #expect(!saved)
        #expect(s.banner != nil)
        s.rescan()
        #expect(s.status(of: s.photos[0]) == .kept)
        try FileManager.default.removeItem(at: dir)
        s.rescan()
        #expect(lib.session().status(of: s.photos[0]) == .kept)
    }

    @Test func takesOverCassini01() throws {
        let lib = try Library()
        try lib.shoot(day, "DSCF0001"); try lib.shoot(day, "DSCF0002"); try lib.shoot(day, "DSCF0003")
        var m = ImportManifest(day: day)
        for n in 1...3 { for e in ["RAF", "JPG"] {
            m.files.append(.init(file: "DSCF000\(n).\(e)", originalName: "DSCF000\(n).\(e)", captured: "2026-12-01T1\(n):00:00", size: 1,
                                 route: "usb", importedAt: "2026-12-02T08:00:00Z", camera: "X100VI"))
        } }
        try lib.write("\(day)/manifest.json", JSONEncoder().encode(m))
        let recipe = String(decoding: try JSONEncoder().encode(SimulatedEngine.slots[2]), as: UTF8.self)
        try lib.write("\(day)/review.json", Data("""
        {"version":2,"entries":{
          "DSCF0001":{"stem":"DSCF0001","status":"sent","look":"C3","lookName":"Classic Neg","recipe":\(recipe),"photosAssetID":"abc"},
          "DSCF0002":{"stem":"DSCF0002","status":"kept","look":"C3","lookName":"Classic Neg","recipe":\(recipe),"output":"developed/DSCF0002.JPG"}}}
        """.utf8))
        try lib.write("\(day)/developed/DSCF0002.JPG", Pixel.jpeg(5))

        let s = lib.session()
        let r = try #require(s.store.days[day]?.photos)
        #expect(r["DSCF0001"]?.status == .sent)
        #expect(r["DSCF0001"]?.rendered?.recipe == SimulatedEngine.slots[2])
        #expect(r["DSCF0002"]?.status == .kept)
        #expect(r["DSCF0002"]?.rendered == nil)
        #expect(r["DSCF0003"]?.raw == true)
        #expect(s.store.memory.completeThrough == "2026-12-01T13:00:00")
        for f in ["manifest.json", "review.json", "developed"] { #expect(!lib.exists("\(day)/\(f)")) }
        #expect(lib.trashed() == ["developed", "review.json"])
    }
}
