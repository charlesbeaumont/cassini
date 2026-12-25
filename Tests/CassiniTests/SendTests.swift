import Foundation
import Testing
@testable import Cassini

@MainActor
struct SendTests {
    struct Refused: Error {}
    let day = "2026-12-01"

    @Test func sendsOnceAndTrashesRejected() async throws {
        let lib = try Library()
        for n in 1...3 { try lib.shoot(day, "DSCF000\(n)") }
        let s = lib.session(FakeEngine())
        s.select("\(day)/DSCF0001"); s.keep()
        s.select("\(day)/DSCF0002"); s.keep()
        s.select("\(day)/DSCF0003"); s.reject()
        var added: [String] = []
        s.sender.allowed = { true }
        s.sender.add = { _, _, stem in
            if stem == "DSCF0002", !added.contains("again") { added.append("again"); throw Refused() }
            added.append(stem)
            return "id-\(stem)"
        }
        await s.sender.send(day, session: s)?.value
        // The first one is on record even though the second failed, also after a restart.
        #expect(lib.session().store.days[day]?.photos["DSCF0001"]?.photosAssetID == "id-DSCF0001")
        #expect(lib.exists("\(day)/DSCF0003.RAF"))
        await s.sender.send(day, session: s)?.value
        #expect(added == ["DSCF0001", "again", "DSCF0002"])
        #expect(lib.trashed() == ["DSCF0003.JPG", "DSCF0003.RAF"])
    }

    @Test func refusesWithoutTheFinalJPEG() async throws {
        let lib = try Library()
        try lib.shoot(day, "DSCF0001")
        let s = lib.session(FakeEngine())
        await connect(s)
        s.select("\(day)/DSCF0001"); s.pick(slot: 1)
        let offline = lib.session()
        offline.select("\(day)/DSCF0001"); offline.keep()
        offline.sender.allowed = { true }
        offline.sender.add = { _, _, _ in Issue.record("sent an unfinished photo"); return "" }
        await offline.sender.send(day, session: offline)?.value
        guard case .failed = offline.sender.phase else { Issue.record("not refused"); return }
    }
}
