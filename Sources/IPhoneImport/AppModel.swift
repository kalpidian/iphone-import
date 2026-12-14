import Foundation
import CoreGraphics
import Observation
import ImportCore

/// Owns the phone session, the library and the import. The views read it; they decide nothing.
@MainActor @Observable final class AppModel {
    /// `--demo`: a made-up phone, imports go to a temporary folder. For screenshots and trying the app.
    static let isDemo = CommandLine.arguments.contains("--demo")
    private let realSource: ImageCaptureSource?
    private let demoSource: DemoSource?
    var source: DeviceSource { (demoSource as DeviceSource?) ?? realSource! }
    let session: PhoneSession
    let library = Library()

    var destination: URL = AppModel.isDemo
        ? FileManager.default.temporaryDirectory.appendingPathComponent("iPhone Import demo")
        : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/iPhone")
    var importing = false
    var progress = ImportProgress(filesDone: 0, filesTotal: 0, bytesDone: 0, bytesTotal: 0, currentFile: nil)
    var report: ImportReport?
    var unfinishedLedger: URL?
    private var importer: Importer?
    private var started = false

    init() {
        if Self.isDemo { demoSource = DemoSource(); realSource = nil } else { realSource = ImageCaptureSource(); demoSource = nil }
        session = PhoneSession(source: (demoSource as DeviceSource?) ?? realSource!)
    }

    func thumbnail(for name: String) async -> CGImage? {
        if let demoSource { return await demoSource.thumbnail(for: name) }
        return await realSource?.thumbnail(for: name)
    }

    func start() {
        guard !started else { return }
        started = true
        if !Self.isDemo { try? Ledger.deleteOlderThan(days: 30, in: Ledger.defaultFolder, now: Date()) }
        offerNextUnfinished()
        session.start()
        demoSource?.start()
        realSource?.start()
    }

    /// A dropped cable empties the session's file list. Keep the grid and the selection until the phone is back.
    func filesChanged() {
        if session.files.isEmpty, session.state == .reconnecting { return }
        library.replaceItems(pairLivePhotos(session.files))
    }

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
        let ledger = resume.map { Ledger(existing: $0) } ?? Ledger(folder: ledgerFolder)
        let imp = Importer(source: source, destination: destination, ledger: ledger)
        imp.onProgress = { [weak self] p in
            Task { @MainActor in
                // Updates hop to the main actor in separate Tasks and can arrive out of order. Never step back.
                guard let self, p.filesDone >= self.progress.filesDone, p.bytesDone >= self.progress.bytesDone else { return }
                self.progress = p
            }
        }
        importer = imp; importing = true; report = nil
        progress = ImportProgress(filesDone: 0, filesTotal: items.reduce(0) { $0 + $1.files.count },
                                  bytesDone: 0, bytesTotal: items.reduce(0) { $0.addingProgressBytes($1.totalBytes) }, currentFile: nil)
        Task {
            let r = if let resume { await imp.resume(from: resume, items: items, deleteAfter: deleteAfter) }
                    else { await imp.run(items, deleteAfter: deleteAfter) }
            report = r; importing = false; importer = nil
            if resume != nil { unfinishedLedger = nil }
            if r.deleted > 0 { library.clearSelection() }
        }
    }

    func cancelImport() { importer?.cancel() }

    /// Closes the offered unfinished import, then offers the next one, if any.
    func dismissUnfinished() {
        if let unfinishedLedger { try? Ledger.dismiss(unfinishedLedger) }
        offerNextUnfinished()
    }

    /// Demo mode keeps its ledgers apart, so it never offers, resumes or dismisses a real import.
    var ledgerFolder: URL { Self.isDemo ? destination.appendingPathComponent(".ledgers") : Ledger.defaultFolder }

    func offerNextUnfinished() {
        unfinishedLedger = (try? Ledger.unfinished(in: ledgerFolder))?.last
    }
}
