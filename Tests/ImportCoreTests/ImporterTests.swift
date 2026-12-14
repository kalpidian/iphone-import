import Foundation
import Testing
@testable import ImportCore

private func tempFolder(_ tag: String) -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(tag)-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}
private struct Rig {
    let phone: FakeDeviceSource
    let dest: URL
    let ledger: Ledger
    let importer: Importer
    init(_ files: [RawFile]) {
        phone = FakeDeviceSource(files: files)
        dest = tempFolder("dest")
        ledger = Ledger(folder: tempFolder("ledgers"))
        importer = Importer(source: phone, destination: dest, ledger: ledger)
    }
    var items: [DeviceItem] { pairLivePhotos(phone.files) }
    func onDisk(_ name: String) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: dest.appendingPathComponent(name).path))?[.size] as? Int64
    }
    func steps(_ file: String) -> [LedgerStep] { ((try? Ledger.read(ledger.url)) ?? []).filter { $0.file == file }.map(\.step) }
}

@Test func copiesBothFilesOfALivePhoto() async {
    let r = Rig([jpg("IMG_1", size: 10, sidecars: [mov("IMG_1", seconds: 2, size: 20)])])
    let rep = await r.importer.run(r.items, deleteAfter: false)
    #expect(rep.copied == 1)
    #expect(r.onDisk("IMG_1.JPG") == 10)
    #expect(r.onDisk("IMG_1.MOV") == 20)
}

@Test func checkedOnMacOnlyWhenSizesMatch() async {
    let r = Rig([jpg("IMG_1", size: 10)])
    _ = await r.importer.run(r.items, deleteAfter: false)
    #expect(r.steps("IMG_1.JPG") == [.listed, .copying, .copied, .checked_on_mac])
}

@Test func sameNameSameSizeIsSkipped() async throws {
    let r = Rig([jpg("IMG_1", size: 10)])
    try Data(count: 10).write(to: r.dest.appendingPathComponent("IMG_1.JPG"))
    let rep = await r.importer.run(r.items, deleteAfter: false)
    #expect(rep.skipped == 1)
    #expect(r.phone.downloads.isEmpty)
    #expect(r.steps("IMG_1.JPG").last == .already_on_mac)
}

@Test func sameNameDifferentSizeGetsSuffix() async throws {
    let r = Rig([heic("IMG_0001", size: 10)])
    try Data(count: 99).write(to: r.dest.appendingPathComponent("IMG_0001.HEIC"))
    _ = await r.importer.run(r.items, deleteAfter: false)
    #expect(r.onDisk("IMG_0001.HEIC") == 99)
    #expect(r.onDisk("IMG_0001 (2).HEIC") == 10)
}

@Test func partialCopyIsRemovedAndRetried() async {
    let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
    r.phone.failOnce = ["IMG_1.JPG"]
    let first = await r.importer.run(r.items, deleteAfter: false)
    #expect(first.failed["IMG_1.JPG"] != nil)
    #expect(r.onDisk("IMG_1.JPG") == nil)
    #expect(r.onDisk("IMG_1.JPG.partial") == nil)
    #expect(!r.steps("IMG_1.JPG").contains(.copied))
    let again = await r.importer.resume(from: r.ledger.url, items: r.items, deleteAfter: false)
    #expect(again.failed.isEmpty)
    #expect(r.onDisk("IMG_1.JPG") == 10)
}

@Test func writeFailureStopsAndDeletesNothing() async throws {
    let r = Rig([jpg("IMG_1", size: 10)])
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: r.dest.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: r.dest.path) }
    let rep = await r.importer.run(r.items, deleteAfter: true)
    #expect(rep.failed["IMG_1.JPG"] != nil)
    #expect(r.phone.deleteCalls == 0)
}

@Test func deleteOnlyFilesCheckedOnMac() async {
    let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
    r.phone.failOnce = ["IMG_2.JPG"]
    let rep = await r.importer.run(r.items, deleteAfter: true)
    #expect(r.phone.deleteCalls == 0)
    #expect(rep.deleted == 0)
    #expect(r.phone.files.count == 2)
}

@Test func deleteSuccessIsVerifiedByRelisting() async {
    let r = Rig([jpg("IMG_1", size: 10)])
    r.phone.deleteLies = ["IMG_1.JPG"]
    let rep = await r.importer.run(r.items, deleteAfter: true)
    #expect(rep.deleted == 0)
    #expect(rep.notDeleted["IMG_1.JPG"] == "still on iPhone after delete")
    #expect(r.steps("IMG_1.JPG").last == .delete_failed)
}

@Test func lockedDuringDeleteReportsEachFile() async {
    let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
    r.phone.deleteFailures = ["IMG_1.JPG": "iPhone is locked"]
    let rep = await r.importer.run(r.items, deleteAfter: true)
    #expect(rep.notDeleted == ["IMG_1.JPG": "iPhone is locked"])
    #expect(rep.deleted == 1)
    #expect(r.steps("IMG_2.JPG").last == .gone_from_phone)
}

@Test func resumeSkipsFilesAlreadyCopied() async {
    let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
    r.phone.failOnce = ["IMG_2.JPG"]
    _ = await r.importer.run(r.items, deleteAfter: false)
    #expect(r.phone.downloads == ["IMG_1.JPG", "IMG_2.JPG"])
    _ = await r.importer.resume(from: r.ledger.url, items: r.items, deleteAfter: false)
    #expect(r.phone.downloads == ["IMG_1.JPG", "IMG_2.JPG", "IMG_2.JPG"])
}

@Test func deleteOffNeverCallsDelete() async {
    let r = Rig([jpg("IMG_1", size: 10)])
    _ = await r.importer.run(r.items, deleteAfter: false)
    #expect(r.phone.deleteCalls == 0)
}

@Test func cancelStopsAfterCurrentFileAndDeletesNothing() async {
    let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
    r.phone.onDownload = { _ in r.importer.cancel() }
    let rep = await r.importer.run(r.items, deleteAfter: true)
    #expect(r.phone.downloads == ["IMG_1.JPG"])
    #expect(r.onDisk("IMG_1.JPG") == 10)
    #expect(r.phone.deleteCalls == 0)
    #expect(rep.copied == 1)
}

@Test func importStoppedByAFailedCopyIsUnfinished() async throws {
    let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
    r.phone.failOnce = ["IMG_1.JPG"]
    _ = await r.importer.run(r.items, deleteAfter: false)
    let folder = r.ledger.url.deletingLastPathComponent()
    #expect(try Ledger.unfinished(in: folder).map(\.lastPathComponent) == [r.ledger.url.lastPathComponent])
}

@Test func everySelectedFileIsListedBeforeCopying() async {
    let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
    r.phone.failOnce = ["IMG_1.JPG"]
    _ = await r.importer.run(r.items, deleteAfter: false)
    #expect(r.steps("IMG_2.JPG") == [.listed])
}

@Test func resumeRecopiesVerifiedFilesMissingFromDestination() async {
    let r = Rig([jpg("IMG_1", size: 10)])
    _ = await r.importer.run(r.items, deleteAfter: false)
    let otherDest = FileManager.default.temporaryDirectory.appendingPathComponent("dest2-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: otherDest, withIntermediateDirectories: true)
    let second = Importer(source: r.phone, destination: otherDest, ledger: r.ledger)
    let rep = await second.resume(from: r.ledger.url, items: r.items, deleteAfter: false)
    #expect(rep.copied == 1)
    #expect(FileManager.default.fileExists(atPath: otherDest.appendingPathComponent("IMG_1.JPG").path))
}

@Test func progressCountsBytesWhileAFileIsCopying() async {
    let r = Rig([mov("IMG_9", seconds: 55, size: 1000)])
    let seen = ProgressLog()
    r.importer.onProgress = { p in seen.add(p) }
    _ = await r.importer.run(r.items, deleteAfter: false)
    let midFile = seen.all.filter { $0.filesDone == 0 && $0.bytesDone > 0 && $0.bytesDone < 1000 }
    #expect(!midFile.isEmpty)
    #expect(midFile.first?.currentFile == "IMG_9.MOV")
    #expect(seen.all.last?.bytesDone == 1000)
    #expect(seen.all.last?.bytesTotal == 1000)
}

final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [ImportProgress] = []
    func add(_ p: ImportProgress) { lock.withLock { items.append(p) } }
    var all: [ImportProgress] { lock.withLock { items } }
}

@Test func reportListsSavedFileNames() async throws {
    let r = Rig([jpg("IMG_1", size: 10, sidecars: [mov("IMG_1", seconds: 2, size: 20)]), heic("IMG_0001", size: 10, created: day0.addingTimeInterval(-60))])
    try Data(count: 99).write(to: r.dest.appendingPathComponent("IMG_0001.HEIC"))
    let rep = await r.importer.run(r.items, deleteAfter: false)
    #expect(rep.saved.sorted() == ["IMG_0001 (2).HEIC", "IMG_1.JPG", "IMG_1.MOV"])
}

@Test func duplicateNamesInOneImportAreBothCopied() async {
    let r = Rig([heic("IMG_0001", size: 10, id: "a"), heic("IMG_0001", size: 20, created: day0.addingTimeInterval(-60), id: "b")])
    let rep = await r.importer.run(r.items, deleteAfter: false)
    #expect(rep.failed.isEmpty)
    #expect(rep.copied == 2)
    #expect(Set([r.onDisk("IMG_0001.HEIC"), r.onDisk("IMG_0001 (2).HEIC")]) == [10, 20])
}

@Test func sameSizeTwinsInOneImportAreBothCopied() async {
    let r = Rig([jpg("IMG_4056", size: 10, id: "a"), jpg("IMG_4056", size: 10, created: day0.addingTimeInterval(-60), id: "b")])
    let rep = await r.importer.run(r.items, deleteAfter: false)
    #expect(rep.copied == 2)
    #expect(r.onDisk("IMG_4056 (2).JPG") == 10)
}

@Test func relistUnavailableIsNotProofOfDeletion() async {
    let r = Rig([jpg("IMG_1", size: 10)])
    r.phone.relistUnavailable = true
    r.phone.deleteLies = ["IMG_1.JPG"]
    let rep = await r.importer.run(r.items, deleteAfter: true)
    #expect(rep.deleted == 0)
    #expect(rep.notDeleted["IMG_1.JPG"] == "could not re-check the iPhone after delete")
}

@Test func editedVersionNotImportedBlocksDeleteOfOriginal() async {
    let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_E1", size: 10, created: day0.addingTimeInterval(-60))])
    let original = r.items.filter { $0.id == "IMG_1.JPG" }
    let rep = await r.importer.run(original, deleteAfter: true)
    #expect(rep.deleted == 0)
    #expect(rep.notDeleted["IMG_1.JPG"] == "edited version IMG_E1.JPG is not in this import")
    #expect(r.phone.files.count == 2)
}

@Test func filesRemovedByTheIPhoneButNotImportedAreReported() async {
    let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_9", size: 10, created: day0.addingTimeInterval(-60))])
    r.phone.deleteAlsoRemoves = ["IMG_1.JPG": ["IMG_9.JPG"]]
    let one = r.items.filter { $0.id == "IMG_1.JPG" }
    let rep = await r.importer.run(one, deleteAfter: true)
    #expect(rep.alsoRemoved == ["IMG_9.JPG"])
}

/// A ledger whose folder path is an existing file: every append throws.
private func brokenLedger() -> Ledger {
    let blocker = tempFolder("blocker").appendingPathComponent("not-a-folder")
    try! Data().write(to: blocker)
    return Ledger(folder: blocker)
}

@Test func ledgerWriteFailureStopsAndDeletesNothing() async {
    let phone = FakeDeviceSource(files: [jpg("IMG_1", size: 10)])
    let imp = Importer(source: phone, destination: tempFolder("dest"), ledger: brokenLedger())
    let rep = await imp.run(pairLivePhotos(phone.files), deleteAfter: true)
    #expect(phone.deleteCalls == 0)
    #expect(rep.deleted == 0)
    #expect(rep.failed["IMG_1.JPG"] == "could not write the import record")
}

@Test func ledgerFailureMidImportDeletesNothing() async {
    // The ledger folder is replaced by a plain file while IMG_2 downloads, so later appends throw.
    let r = Rig([jpg("IMG_1", size: 10), jpg("IMG_2", size: 10, created: day0.addingTimeInterval(-60))])
    let folder = r.ledger.url.deletingLastPathComponent()
    r.phone.onDownload = { f in
        guard f.name == "IMG_2.JPG" else { return }
        try? FileManager.default.removeItem(at: folder)
        try? Data().write(to: folder)
    }
    let rep = await r.importer.run(r.items, deleteAfter: true)
    #expect(r.phone.deleteCalls == 0)
    #expect(rep.failed["IMG_2.JPG"] == "could not write the import record")
}

@Test func fileGoneAfterDeleteCountsAsDeletedWhateverDeleteReported() async {
    let r = Rig([heic("IMG_1", size: 10, sidecars: [mov("IMG_1", seconds: 2, size: 20)])])
    r.phone.deleteAlsoRemoves = ["IMG_1.HEIC": ["IMG_1.MOV"]]
    r.phone.deleteFailures = ["IMG_1.MOV": "file is no longer on the iPhone"]
    let rep = await r.importer.run(r.items, deleteAfter: true)
    #expect(rep.notDeleted.isEmpty)
    #expect(rep.deleted == 1)
    #expect(r.steps("IMG_1.MOV").last == .gone_from_phone)
}
