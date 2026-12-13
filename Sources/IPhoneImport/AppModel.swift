import Foundation
import Observation
import ImportCore

/// Owns the phone session, the library and the import. The views read it; they decide nothing.
@MainActor @Observable final class AppModel {
    let source = ImageCaptureSource()
    let session: PhoneSession
    let library = Library()

    var destination: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/iPhone")
    var importing = false
    var progress = ImportProgress(filesDone: 0, filesTotal: 0, bytesDone: 0, bytesTotal: 0, currentFile: nil)
    var report: ImportReport?
    var unfinishedLedger: URL?
    private var importer: Importer?
    private var started = false

    init() { session = PhoneSession(source: source) }

    func start() {
        guard !started else { return }
        started = true
        try? Ledger.deleteOlderThan(days: 30, in: Ledger.defaultFolder, now: Date())
        unfinishedLedger = (try? Ledger.unfinished(in: Ledger.defaultFolder))?.last
        session.start()
        source.start()
    }

    func filesChanged() { library.replaceItems(pairLivePhotos(session.files)) }

    func startImport(deleteAfter: Bool, resume: URL? = nil) {
        let items: [DeviceItem]
        if let resume {
            let inLedger = Set(((try? Ledger.read(resume)) ?? []).map(\.file))
            items = library.items.filter { $0.files.contains { inLedger.contains($0.name) } }
        } else {
            items = library.selectedItems
        }
        guard !items.isEmpty, !importing else { return }
        try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let ledger = resume.map { Ledger(existing: $0) } ?? Ledger(folder: Ledger.defaultFolder)
        let imp = Importer(source: source, destination: destination, ledger: ledger)
        imp.onProgress = { [weak self] p in Task { @MainActor in self?.progress = p } }
        importer = imp; importing = true; report = nil
        progress = ImportProgress(filesDone: 0, filesTotal: items.reduce(0) { $0 + $1.files.count },
                                  bytesDone: 0, bytesTotal: items.reduce(0) { $0 + $1.totalBytes }, currentFile: nil)
        Task {
            let r = if let resume { await imp.resume(from: resume, items: items, deleteAfter: deleteAfter) }
                    else { await imp.run(items, deleteAfter: deleteAfter) }
            report = r; importing = false; importer = nil
            if resume != nil { unfinishedLedger = nil }
            if r.deleted > 0 { library.clearSelection() }
        }
    }

    func cancelImport() { importer?.cancel() }
}
