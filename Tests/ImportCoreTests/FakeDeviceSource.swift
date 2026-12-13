import Foundation
@testable import ImportCore

struct FakeError: Error, LocalizedError { let errorDescription: String? }

/// A scripted phone. Files live in `files`; download writes `size` bytes.
final class FakeDeviceSource: DeviceSource, @unchecked Sendable {
    var files: [RawFile]
    var failOnce: Set<String> = []          // download throws once, after writing half the bytes
    var deleteFailures: [String: String] = [:]
    var deleteLies: Set<String> = []        // reports success but the file stays
    var onDownload: ((RawFile) -> Void)?
    private(set) var deleteCalls = 0
    private(set) var downloads: [String] = []

    init(files: [RawFile]) { self.files = files }

    let events = AsyncStream<DeviceEvent> { _ in }
    func openSession() async {}
    func list() async -> [RawFile] { files }

    func download(_ file: RawFile, to url: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
        downloads.append(file.name)
        onDownload?(file)
        progress(file.size / 2)
        if failOnce.remove(file.name) != nil {
            try Data(count: Int(file.size / 2)).write(to: url)
            throw FakeError(errorDescription: "cable disconnected")
        }
        try Data(count: Int(file.size)).write(to: url)
    }

    func delete(_ toDelete: [RawFile]) async -> [String: String] {
        deleteCalls += 1
        var failed: [String: String] = [:]
        for f in toDelete {
            if let r = deleteFailures[f.name] { failed[f.name] = r; continue }
            if deleteLies.contains(f.name) { continue }
            files.removeAll { $0.name == f.name }
            files = files.map { RawFile(name: $0.name, uti: $0.uti, size: $0.size, created: $0.created, duration: $0.duration,
                                        sidecars: $0.sidecars.filter { $0.name != f.name }) }
        }
        return failed
    }
}
