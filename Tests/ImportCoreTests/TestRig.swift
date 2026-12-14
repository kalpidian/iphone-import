import Foundation
@testable import ImportCore

// Shared by ImporterTests and SecurityTests (moved from ImporterTests.swift).

func tempFolder(_ tag: String) -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(tag)-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}
struct Rig {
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
