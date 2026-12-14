import Foundation
import Testing
@testable import ImportCore

private func tempFolder() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("ledger-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}
private let now = Date(timeIntervalSince1970: 1_765_600_000)
private func ev(_ file: String, _ step: LedgerStep, bytes: Int64? = nil) -> LedgerEvent {
    LedgerEvent(t: now, file: file, step: step, bytes: bytes, reason: nil, savedAs: nil)
}

@Test func appendWritesOneJsonLinePerEvent() throws {
    let l = Ledger(folder: tempFolder(), now: { now })
    try l.append(ev("IMG_1.JPG", .listed))
    try l.append(ev("IMG_1.JPG", .copied, bytes: 10))
    let lines = try String(contentsOf: l.url, encoding: .utf8).split(separator: "\n")
    #expect(lines.count == 2)
    #expect(lines[1].contains("\"step\":\"copied\""))
}

@Test func fileNameIsTheImportStartTime() {
    let l = Ledger(folder: tempFolder(), now: { now })
    #expect(l.url.lastPathComponent.hasSuffix(".jsonl"))
    #expect(l.url.lastPathComponent.count == "2025-12-13T04-26-40.jsonl".count)
}

@Test func readReturnsEventsInOrder() throws {
    let l = Ledger(folder: tempFolder(), now: { now })
    try l.append(ev("A", .listed)); try l.append(ev("B", .listed)); try l.append(ev("A", .copied))
    #expect(try Ledger.read(l.url).map(\.file) == ["A", "B", "A"])
}

@Test func lastStepPerFile() throws {
    let events = [ev("A", .listed), ev("A", .copied), ev("B", .listed)]
    #expect(Ledger.lastStep(in: events) == ["A": .copied, "B": .listed])
}

@Test func unfinishedFindsInterruptedImport() throws {
    let f = tempFolder()
    let l = Ledger(folder: f, now: { now })
    try l.append(ev("A", .listed)); try l.append(ev("A", .copying))
    #expect(try Ledger.unfinished(in: f).map(\.lastPathComponent) == [l.url.lastPathComponent])
}

@Test func finishedImportIsNotUnfinished() throws {
    let f = tempFolder()
    let l = Ledger(folder: f, now: { now })
    try l.append(ev("A", .checked_on_mac)); try l.append(ev("B", .gone_from_phone)); try l.append(ev("C", .delete_failed))
    #expect(try Ledger.unfinished(in: f).isEmpty)
}

@Test func deletesLedgersOlderThan30Days() throws {
    let f = tempFolder()
    let old = Ledger(folder: f, now: { now.addingTimeInterval(-31 * 86400) })
    let recent = Ledger(folder: f, now: { now.addingTimeInterval(-29 * 86400) })
    try old.append(ev("A", .listed)); try recent.append(ev("B", .listed))
    try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-31 * 86400)], ofItemAtPath: old.url.path)
    try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-29 * 86400)], ofItemAtPath: recent.url.path)
    try Ledger.deleteOlderThan(days: 30, in: f, now: now)
    #expect(!FileManager.default.fileExists(atPath: old.url.path))
    #expect(FileManager.default.fileExists(atPath: recent.url.path))
}

@Test func truncatedLastLineIsIgnored() throws {
    let l = Ledger(folder: tempFolder(), now: { now })
    try l.append(ev("A", .listed))
    let h = try FileHandle(forWritingTo: l.url); try h.seekToEnd(); try h.write(contentsOf: Data("{\"t\":\"20".utf8)); try h.close()
    #expect(try Ledger.read(l.url).count == 1)
}

@Test func dismissedLedgerIsNotUnfinished() throws {
    let folder = tempFolder()
    let l = Ledger(folder: folder, now: { now })
    try l.append(ev("IMG_1.JPG", .listed))
    try l.append(ev("IMG_2.JPG", .checked_on_mac))
    try Ledger.dismiss(l.url, now: now)
    #expect(try Ledger.unfinished(in: folder).isEmpty)
    let events = try Ledger.read(l.url)
    #expect(events.filter { $0.step == .dismissed }.map(\.file) == ["IMG_1.JPG"])
}

@Test func dismissMarksEveryOpenFileById() throws {
    let folder = tempFolder()
    let l = Ledger(folder: folder, now: { now })
    try l.append(LedgerEvent(t: now, file: "IMG_1.JPG", step: .listed, id: "a"))
    try l.append(LedgerEvent(t: now, file: "IMG_1.JPG", step: .copying, id: "b"))
    try Ledger.dismiss(l.url, now: now)
    #expect(Set(try Ledger.read(l.url).filter { $0.step == .dismissed }.compactMap(\.id)) == ["a", "b"])
}

@Test func copiedCountCountsDistinctFilesByLastStep() throws {
    let l = Ledger(folder: tempFolder(), now: { now })
    for e in [ev("IMG_1.JPG", .listed), ev("IMG_2.JPG", .listed), ev("IMG_3.JPG", .listed), ev("IMG_4.JPG", .listed),
              ev("IMG_1.JPG", .checked_on_mac), ev("IMG_3.JPG", .already_on_mac), ev("IMG_4.JPG", .copy_failed)] {
        try l.append(e)
    }
    let c = try Ledger.copiedCount(l.url)
    #expect(c.copied == 2)
    #expect(c.total == 4)
}
