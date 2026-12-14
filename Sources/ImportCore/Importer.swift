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
    public var alsoRemoved: [String] = []           // names the iPhone removed that were not in this import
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
    private var savedThisRun: Set<String> = []
    private var ledgerBroken = false
    static let ledgerFailure = "could not write the import record"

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
    /// A3=B4: only the items the ledger names (by file id) are taken from `items`, and phone files are deleted only
    /// when the original import chose to delete (a ledger without that choice never deletes). `allowDelete: false`
    /// never deletes. Deleting also needs the iPhone the original import recorded to be the one connected.
    public func resume(from ledgerURL: URL, items: [DeviceItem], allowDelete: Bool = true) async -> ImportReport {
        ledger = Ledger(existing: ledgerURL)
        let events = (try? Ledger.read(ledgerURL)) ?? []
        let listed = events.filter { $0.step == .listed }
        let chosenDelete = !listed.isEmpty && listed.allSatisfy { $0.deleteAfter == true }
        let devices = Set(listed.map(\.device))
        let originalDevice = devices.count == 1 ? devices.first! : nil   // nil (unknown) never matches a phone
        return await importItems(Self.itemsToResume(events, in: items), deleteAfter: allowDelete && chosenDelete,
                                 done: Ledger.lastStep(in: events), originalIdentity: .some(originalDevice))
    }

    /// The items of `items` that the unfinished import in `ledgerURL` was started with.
    public static func itemsToResume(from ledgerURL: URL, in items: [DeviceItem]) -> [DeviceItem] {
        itemsToResume((try? Ledger.read(ledgerURL)) ?? [], in: items)
    }

    private static func itemsToResume(_ events: [LedgerEvent], in items: [DeviceItem]) -> [DeviceItem] {
        let keys = Set(events.map { $0.id ?? $0.file })   // the key `log` writes: the file id, or the name when they are equal
        return items.filter { $0.files.contains { keys.contains($0.id) } }
    }

    private func log(_ file: RawFile, _ step: LedgerStep, bytes: Int64? = nil, reason: String? = nil, savedAs: String? = nil,
                     deleteAfter: Bool? = nil, device: String? = nil) {
        do {
            try ledger.append(LedgerEvent(t: Date(), file: file.name, step: step, bytes: bytes, reason: reason, savedAs: savedAs,
                                          id: file.id == file.name ? nil : file.id, deleteAfter: deleteAfter, device: device))
        } catch { ledgerBroken = true }
    }

    /// `originalIdentity` is set on resume: the iPhone the original import recorded, which the delete step must see.
    private func importItems(_ items: [DeviceItem], deleteAfter: Bool, done: [String: LedgerStep],
                             originalIdentity: String?? = nil) async -> ImportReport {
        resetCancel()
        savedThisRun = []
        ledgerBroken = false
        var report = ImportReport()
        var startIdentity: String? = nil
        if deleteAfter {
            if let originalIdentity { startIdentity = originalIdentity } else { startIdentity = await source.deviceIdentity() }
        }
        var verified: [RawFile] = []
        var stopped = false
        var prog = ImportProgress(filesDone: 0, filesTotal: items.reduce(0) { $0 + $1.files.count },
                                  bytesDone: 0, bytesTotal: items.reduce(0) { $0.addingProgressBytes($1.totalBytes) }, currentFile: nil)
        onProgress?(prog)
        for f in items.flatMap(\.files) where done[f.id] == nil { log(f, .listed, deleteAfter: deleteAfter, device: startIdentity) }

        itemLoop: for item in items {
            var newlyCopied = false, allAlready = true
            for file in item.files {
                if isCancelled { report.cancelled = true; stopped = true; break itemLoop }
                prog.currentFile = file.name
                let bytesBefore = prog.bytesDone
                defer { prog.filesDone += 1; prog.bytesDone = bytesBefore.addingProgressBytes(file.size); onProgress?(prog) }
                let snapshot = prog
                switch done[file.id] {
                case .gone_from_phone?:
                    allAlready = false; continue
                // checked_on_mac / already_on_mac: copy() re-checks the destination folder,
                // so a file verified in another folder is copied again.
                default: break
                }
                switch await copy(file, progress: { [onProgress] got in
                    var p = snapshot; p.bytesDone = bytesBefore.addingProgressBytes(got); onProgress?(p)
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
                if ledgerBroken {
                    report.failed[file.name] = Self.ledgerFailure
                    stopped = true
                    break itemLoop
                }
            }
            if newlyCopied { report.copied += 1 } else if allAlready { report.skipped += 1 }
        }

        // Delete only when every file reached the Mac safely and nothing stopped the run.
        guard deleteAfter, !stopped, !verified.isEmpty else { return report }
        guard let before = await source.list() else {
            for f in verified { report.notDeleted[f.name] = "iPhone not connected"; log(f, .delete_failed, reason: "iPhone not connected") }
            return report
        }
        let beforeAll = before.flatMap { [$0] + $0.sidecars }

        // An edited version (IMG_E1234) left on the phone may be removed with its original. Keep both.
        let verifiedIDs = Set(verified.map(\.id))
        var toDelete = verified
        for item in items where item.files.allSatisfy({ verifiedIDs.contains($0.id) }) {
            var reason: String?
            if let edited = editedName(of: item.primary.name),
               let left = beforeAll.first(where: { ($0.name as NSString).deletingPathExtension == edited && !verifiedIDs.contains($0.id) }) {
                reason = "edited version \(left.name) is not in this import"
            } else if let original = originalName(of: item.primary.name),
                      let left = beforeAll.first(where: { ($0.name as NSString).deletingPathExtension == original && !verifiedIDs.contains($0.id) }) {
                reason = "original \(left.name) is not in this import"
            }
            if let reason {
                let ids = Set(item.files.map(\.id))
                toDelete.removeAll { ids.contains($0.id) }
                report.notDeleted[item.primary.name] = reason
                for f in item.files { log(f, .delete_failed, reason: reason) }
            }
        }
        guard !toDelete.isEmpty else { return report }

        // The file ids belong to the phone at import start. Delete nothing on another or unidentified phone.
        let nowIdentity = await source.deviceIdentity()
        if startIdentity == nil || nowIdentity == nil || nowIdentity != startIdentity {
            let reason = (startIdentity == nil || nowIdentity == nil) ? "could not identify the iPhone" : "a different iPhone is connected"
            for f in toDelete { report.notDeleted[f.name] = reason; log(f, .delete_failed, reason: reason) }
            return report
        }

        for f in toDelete { log(f, .delete_requested) }
        let failures = await source.delete(toDelete)
        guard let after = await source.list() else {
            for f in toDelete {
                let reason = failures[f.name] ?? "could not re-check the iPhone after delete"
                report.notDeleted[f.name] = reason; log(f, .delete_failed, reason: reason)
            }
            return report
        }
        let afterIDs = Set(after.flatMap { [$0.id] + $0.sidecars.map(\.id) })
        let requested = Set(toDelete.map(\.id))
        report.alsoRemoved = beforeAll.filter { !afterIDs.contains($0.id) && !requested.contains($0.id) }.map(\.name).sorted()
        var goneIDs = Set<String>()
        for f in toDelete {
            // The re-list is the proof: a file absent from it is gone, whatever the delete call said.
            if !afterIDs.contains(f.id) {
                goneIDs.insert(f.id); log(f, .gone_from_phone)
            } else {
                let reason = failures[f.name] ?? "still on iPhone after delete"
                report.notDeleted[f.name] = reason; log(f, .delete_failed, reason: reason)
            }
        }
        report.deleted = items.filter { item in
            item.files.allSatisfy { goneIDs.contains($0.id) || done[$0.id] == .gone_from_phone }
                && item.files.contains { goneIDs.contains($0.id) }
        }.count
        return report
    }

    private enum CopyResult { case already(String), copied(String), failed(String) }

    private func copy(_ file: RawFile, progress: @escaping @Sendable (Int64) -> Void) async -> CopyResult {
        // A same-name, same-size file already on the Mac counts as "already there" only when its bytes
        // equal the phone file's bytes. The phone file is downloaded once and compared; if it differs,
        // the same download is saved under the next free name.
        var partial: URL?
        func discardPartial() { if let p = partial { try? fm.removeItem(at: p) } }
        var n = 1
        while true {
            let (name, url) = candidate(file, n)
            n += 1
            let existing = try? fm.attributesOfItem(atPath: url.path)
            if let existing {
                guard (existing[.size] as? Int64) == file.size, !savedThisRun.contains(Self.nameKey(name)) else { continue }
            }
            if partial == nil {
                let part = freePartial(for: url)
                partial = part
                log(file, .copying)
                do {
                    try await source.download(file, to: part, progress: progress)
                    let size = (try fm.attributesOfItem(atPath: part.path)[.size] as? Int64) ?? -1
                    guard size == file.size else {
                        discardPartial()
                        let reason = "size on Mac \(size) does not match iPhone \(file.size)"
                        log(file, .copy_failed, reason: reason)
                        return .failed(reason)
                    }
                } catch {
                    discardPartial()
                    let reason = error.localizedDescription
                    log(file, .copy_failed, reason: reason)
                    return .failed(reason)
                }
            }
            guard let part = partial else { continue }
            if existing != nil {
                guard Self.sameBytes(part, url) else { continue }
                discardPartial()
                log(file, .already_on_mac, bytes: file.size, savedAs: name)
                return .already(name)
            }
            do {
                try fm.moveItem(at: part, to: url)
                savedThisRun.insert(Self.nameKey(name))
                log(file, .copied, bytes: file.size)
                log(file, .checked_on_mac, bytes: file.size, savedAs: name)
                return .copied(name)
            } catch {
                discardPartial()
                let reason = error.localizedDescription
                log(file, .copy_failed, reason: reason)
                return .failed(reason)
            }
        }
    }

    /// A ".partial" name that nothing uses yet. A file or link already there may belong to the person,
    /// so it is never written to or removed; the next free numbered name is used instead.
    /// attributesOfItem does not follow links, so a link (even a broken one) counts as taken.
    private func freePartial(for url: URL) -> URL {
        var part = url.appendingPathExtension("partial")
        var k = 2
        while (try? fm.attributesOfItem(atPath: part.path)) != nil {
            part = url.appendingPathExtension("partial\(k)")
            k += 1
        }
        return part
    }

    /// The Mac volume treats names as equal when they differ only by case or Unicode normalization.
    private static func nameKey(_ name: String) -> String { name.precomposedStringWithCanonicalMapping.lowercased() }

    /// True when both files have exactly the same bytes.
    private static func sameBytes(_ a: URL, _ b: URL) -> Bool {
        guard let fa = try? FileHandle(forReadingFrom: a), let fb = try? FileHandle(forReadingFrom: b) else { return false }
        defer { try? fa.close(); try? fb.close() }
        do {
            while true {
                // autoreleasepool frees each chunk; without it memory grows to the file size.
                let result: Bool? = try autoreleasepool {
                    // read(upToCount:) returns nil at end of file.
                    let da = try fa.read(upToCount: 1 << 20) ?? Data()
                    let db = try fb.read(upToCount: 1 << 20) ?? Data()
                    if da != db { return false }
                    return da.isEmpty ? true : nil
                }
                if let result { return result }
            }
        } catch { return false }
    }

    /// iPhone names an edited render IMG_E1234 next to IMG_1234. Returns the edited base name, or nil.
    private func editedName(of name: String) -> String? {
        let base = (name as NSString).deletingPathExtension
        guard let u = base.firstIndex(of: "_"), !base[base.index(after: u)...].hasPrefix("E") else { return nil }
        return String(base[...u]) + "E" + String(base[base.index(after: u)...])
    }

    /// The reverse of editedName: IMG_E1234 returns IMG_1234, or nil when the name is not an edited render.
    private func originalName(of name: String) -> String? {
        let base = (name as NSString).deletingPathExtension
        guard let u = base.firstIndex(of: "_") else { return nil }
        let rest = base[base.index(after: u)...]
        guard rest.hasPrefix("E"), rest.count > 1 else { return nil }
        return String(base[...u]) + String(rest.dropFirst())
    }

    /// A device file name that is safe as one file name in the destination folder.
    /// Keeps the last path component, replaces "/", ":" and NUL with "_", strips leading dots,
    /// caps at 255 UTF-8 bytes. An empty result becomes "unnamed".
    static func safeFileName(_ deviceName: String) -> String {
        // Work on unicode scalars: a separator followed by a combining mark is one Character, not "/".
        var scalars = Array(deviceName.unicodeScalars)
        if let slash = scalars.lastIndex(of: "/") { scalars = Array(scalars[(slash + 1)...]) }
        scalars = scalars.map { $0 == ":" || $0 == "\0" ? "_" : $0 }
        while scalars.first == "." { scalars.removeFirst() }
        var name = String(String.UnicodeScalarView(scalars))
        while name.utf8.count > 255 { name.unicodeScalars.removeLast() }
        return name.isEmpty ? "unnamed" : name
    }

    /// The n-th name to try in the destination folder: "name.ext", "name (2).ext", ...
    private func candidate(_ file: RawFile, _ n: Int) -> (String, URL) {
        let safe = Self.safeFileName(file.name)
        let base = (safe as NSString).deletingPathExtension
        let ext = (safe as NSString).pathExtension
        let name = n == 1 ? safe : "\(base) (\(n))" + (ext.isEmpty ? "" : ".\(ext)")
        return (name, destination.appendingPathComponent(name))
    }
}
