import Foundation

public struct ImportProgress: Sendable, Equatable {
    public var filesDone: Int
    public var filesTotal: Int
    public var bytesDone: Int64
    public var bytesTotal: Int64
    public var currentFile: String?
    public init(filesDone: Int, filesTotal: Int, bytesDone: Int64, bytesTotal: Int64, currentFile: String?) {
        self.filesDone = filesDone; self.filesTotal = filesTotal
        self.bytesDone = bytesDone; self.bytesTotal = bytesTotal; self.currentFile = currentFile
    }
}

public struct ImportReport: Sendable, Equatable {
    public var copied = 0          // items with at least one file newly copied
    public var skipped = 0         // items already on the Mac
    public var deleted = 0         // items with every file verified gone from the phone
    public var notDeleted: [String: String] = [:]   // file name -> reason
    public var failed: [String: String] = [:]       // file name -> reason
    public var cancelled = false
    public var saved: [String] = []                 // names in the destination folder, this run
    public init() {}
}

/// Copies items to the destination, checks each copy, and deletes from the phone
/// only files whose ledger says `checked_on_mac` or `already_on_mac`. Spec 7.4.
public final class Importer: @unchecked Sendable {
    private let source: DeviceSource
    private let destination: URL
    private var ledger: Ledger
    private let fm: FileManager
    private let lock = NSLock()
    private var cancelled = false

    public var onProgress: (@Sendable (ImportProgress) -> Void)?

    public init(source: DeviceSource, destination: URL, ledger: Ledger, fileManager: FileManager = .default) {
        self.source = source; self.destination = destination; self.ledger = ledger; self.fm = fileManager
    }

    public func cancel() { lock.withLock { cancelled = true } }
    private func resetCancel() { lock.withLock { cancelled = false } }
    private var isCancelled: Bool { lock.withLock { cancelled } }

    public func run(_ items: [DeviceItem], deleteAfter: Bool) async -> ImportReport {
        await importItems(items, deleteAfter: deleteAfter, done: [:])
    }

    /// Continues an interrupted import in the same ledger. Files already verified are not copied again.
    public func resume(from ledgerURL: URL, items: [DeviceItem], deleteAfter: Bool) async -> ImportReport {
        ledger = Ledger(existing: ledgerURL)
        let last = (try? Ledger.lastStep(in: Ledger.read(ledgerURL))) ?? [:]
        return await importItems(items, deleteAfter: deleteAfter, done: last)
    }

    private func log(_ file: String, _ step: LedgerStep, bytes: Int64? = nil, reason: String? = nil, savedAs: String? = nil) {
        try? ledger.append(LedgerEvent(t: Date(), file: file, step: step, bytes: bytes, reason: reason, savedAs: savedAs))
    }

    private func importItems(_ items: [DeviceItem], deleteAfter: Bool, done: [String: LedgerStep]) async -> ImportReport {
        resetCancel()
        var report = ImportReport()
        var verified: [RawFile] = []
        var stopped = false
        var prog = ImportProgress(filesDone: 0, filesTotal: items.reduce(0) { $0 + $1.files.count },
                                  bytesDone: 0, bytesTotal: items.reduce(0) { $0 + $1.totalBytes }, currentFile: nil)
        onProgress?(prog)
        for f in items.flatMap(\.files) where done[f.name] == nil { log(f.name, .listed) }

        itemLoop: for item in items {
            var newlyCopied = false, allAlready = true
            for file in item.files {
                if isCancelled { report.cancelled = true; stopped = true; break itemLoop }
                prog.currentFile = file.name
                let bytesBefore = prog.bytesDone
                defer { prog.filesDone += 1; prog.bytesDone = bytesBefore + file.size; onProgress?(prog) }
                let snapshot = prog
                switch done[file.name] {
                case .gone_from_phone?:
                    allAlready = false; continue
                // checked_on_mac / already_on_mac: copy() re-checks the destination folder,
                // so a file verified in another folder is copied again.
                default: break
                }
                switch await copy(file, progress: { [onProgress] got in
                    var p = snapshot; p.bytesDone = bytesBefore + got; onProgress?(p)
                }) {
                case .already(let name):
                    verified.append(file); report.saved.append(name)
                case .copied(let name):
                    verified.append(file); report.saved.append(name); newlyCopied = true; allAlready = false
                case .failed(let reason):
                    report.failed[file.name] = reason
                    stopped = true
                    break itemLoop
                }
            }
            if newlyCopied { report.copied += 1 } else if allAlready { report.skipped += 1 }
        }

        // Delete only when every file reached the Mac safely and nothing stopped the run.
        guard deleteAfter, !stopped, !verified.isEmpty else { return report }
        for f in verified { log(f.name, .delete_requested) }
        let failures = await source.delete(verified)
        let stillThere = Set(await source.list().flatMap { [$0.name] + $0.sidecars.map(\.name) })
        var goneNames = Set<String>()
        for f in verified {
            if let reason = failures[f.name] {
                report.notDeleted[f.name] = reason; log(f.name, .delete_failed, reason: reason)
            } else if stillThere.contains(f.name) {
                let reason = "still on iPhone after delete"
                report.notDeleted[f.name] = reason; log(f.name, .delete_failed, reason: reason)
            } else {
                goneNames.insert(f.name); log(f.name, .gone_from_phone)
            }
        }
        report.deleted = items.filter { item in
            item.files.allSatisfy { goneNames.contains($0.name) || done[$0.name] == .gone_from_phone }
                && item.files.contains { goneNames.contains($0.name) }
        }.count
        return report
    }

    private enum CopyResult { case already(String), copied(String), failed(String) }

    private func copy(_ file: RawFile, progress: @escaping @Sendable (Int64) -> Void) async -> CopyResult {
        let target: URL
        switch destinationFor(file) {
        case .exists(let name):
            log(file.name, .already_on_mac, bytes: file.size, savedAs: name)
            return .already(name)
        case .free(let url):
            target = url
        }
        let partial = target.appendingPathExtension("partial")
        log(file.name, .copying)
        do {
            try await source.download(file, to: partial, progress: progress)
            let size = (try fm.attributesOfItem(atPath: partial.path)[.size] as? Int64) ?? -1
            guard size == file.size else {
                try? fm.removeItem(at: partial)
                let reason = "size on Mac \(size) does not match iPhone \(file.size)"
                log(file.name, .copy_failed, reason: reason)
                return .failed(reason)
            }
            try fm.moveItem(at: partial, to: target)
            log(file.name, .copied, bytes: size)
            log(file.name, .checked_on_mac, bytes: size, savedAs: target.lastPathComponent)
            return .copied(target.lastPathComponent)
        } catch {
            try? fm.removeItem(at: partial)
            let reason = error.localizedDescription
            log(file.name, .copy_failed, reason: reason)
            return .failed(reason)
        }
    }

    private enum Destination { case exists(String), free(URL) }

    /// Same name and size: already on the Mac. Same name, other size: "name (2).ext", "name (3).ext", ...
    private func destinationFor(_ file: RawFile) -> Destination {
        let base = (file.name as NSString).deletingPathExtension
        let ext = (file.name as NSString).pathExtension
        var n = 1
        while true {
            let name = n == 1 ? file.name : "\(base) (\(n))" + (ext.isEmpty ? "" : ".\(ext)")
            let url = destination.appendingPathComponent(name)
            guard let attrs = try? fm.attributesOfItem(atPath: url.path) else { return .free(url) }
            if (attrs[.size] as? Int64) == file.size { return .exists(name) }
            n += 1
        }
    }
}
