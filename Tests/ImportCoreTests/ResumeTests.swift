import Foundation
import Testing
@testable import ImportCore

// A3=B4: a resumed import uses the original import's choices (which files, delete or not), never today's.
@Suite struct ResumeTests {
    @Test func resumeNeverDeletesWhenTheOriginalImportDidNot() async {
        let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
        r.phone.failOnce = ["IMG_2.JPG"]
        _ = await r.importer.run(r.items, deleteAfter: false)
        let rep = await r.importer.resume(from: r.ledger.url, items: r.items)
        #expect(rep.failed.isEmpty)
        #expect(rep.deleted == 0)
        #expect(r.phone.deleteCalls == 0)
    }

    @Test func resumeKeepsTheOriginalChoiceToDelete() async {
        let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
        r.phone.failOnce = ["IMG_2.JPG"]
        _ = await r.importer.run(r.items, deleteAfter: true)
        #expect(r.phone.deleteCalls == 0)
        let rep = await r.importer.resume(from: r.ledger.url, items: r.items)
        #expect(rep.deleted == 2)
    }

    @Test func resumeTakesOnlyItemsFromTheOriginalImport() async {
        // Two phone files share a name; only "a" was chosen in the original import.
        let r = Rig([jpg("IMG_1", size: 10, id: "a"), jpg("IMG_1", size: 10, id: "b"),
                     jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60), id: "c")])
        let chosen = r.items.filter { !$0.files.contains { $0.id == "b" } }
        r.phone.failOnce = ["IMG_2.JPG"]
        _ = await r.importer.run(chosen, deleteAfter: true)
        #expect(Importer.itemsToResume(from: r.ledger.url, in: r.items).flatMap(\.files).map(\.id).sorted() == ["a", "c"])
        _ = await r.importer.resume(from: r.ledger.url, items: r.items)
        // "b" is never copied, checked or asked to be deleted. (The fake phone deletes by name, so it cannot show
        // that "b" stays on the phone; the real phone deletes by id.)
        let events = (try? Ledger.read(r.ledger.url)) ?? []
        #expect(!events.contains { $0.id == "b" })
    }

    @Test func resumeOnADifferentIPhoneDeletesNothing() async {
        let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
        r.phone.failOnce = ["IMG_2.JPG"]
        _ = await r.importer.run(r.items, deleteAfter: true)
        r.phone.identity = "phone-B"   // same file ids, other phone
        let rep = await r.importer.resume(from: r.ledger.url, items: r.items)
        #expect(r.phone.deleteCalls == 0)
        #expect(rep.notDeleted["IMG_1.JPG"] == "a different iPhone is connected")
    }

    @Test func resumeWithDeleteNotAllowedNeverDeletes() async {
        let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
        r.phone.failOnce = ["IMG_2.JPG"]
        _ = await r.importer.run(r.items, deleteAfter: true)
        let rep = await r.importer.resume(from: r.ledger.url, items: r.items, allowDelete: false)
        #expect(rep.failed.isEmpty)
        #expect(r.phone.deleteCalls == 0)
    }
}
