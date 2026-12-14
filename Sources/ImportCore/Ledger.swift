import Foundation

public enum LedgerStep: String, Codable, Sendable {
    case listed, copying, copied, checked_on_mac, already_on_mac, delete_requested, gone_from_phone
    case copy_failed, delete_failed
    case dismissed      // the person closed an import that could not finish

    /// A file whose last step is one of these still has work to do. A failed copy is retried on resume.
    var isOpen: Bool { [.listed, .copying, .copied, .copy_failed, .delete_requested].contains(self) }
}

public struct LedgerEvent: Codable, Sendable, Equatable {
    public let t: Date
    public let file: String
    public let id: String?          // unique file id when names repeat
    public let step: LedgerStep
    public let bytes: Int64?
    public let reason: String?
    public let savedAs: String?
    public let deleteAfter: Bool?   // on `listed`: the person's delete choice for this import (A3=B4)
    public let device: String?      // on `listed`: the iPhone's identity when the import chose to delete

    public init(t: Date, file: String, step: LedgerStep, bytes: Int64? = nil, reason: String? = nil, savedAs: String? = nil, id: String? = nil,
                deleteAfter: Bool? = nil, device: String? = nil) {
        self.t = t; self.file = file; self.id = id; self.step = step; self.bytes = bytes; self.reason = reason; self.savedAs = savedAs
        self.deleteAfter = deleteAfter; self.device = device
    }
}

/// One JSON Lines file per import: one event per line, flushed to disk before append returns. Spec 7.4.
public final class Ledger: @unchecked Sendable {
    public let url: URL
    private let lock = NSLock()

    public static let defaultFolder: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("iPhone Import/ledgers", isDirectory: true)

    public init(folder: URL, now: @escaping () -> Date = Date.init) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        url = folder.appendingPathComponent(f.string(from: now()) + ".jsonl")
    }

    /// Opens an existing ledger to continue it (resume).
    public init(existing url: URL) { self.url = url }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]; return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }()

    public func append(_ e: LedgerEvent) throws {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        var line = try Self.encoder.encode(e); line.append(0x0A)
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        try h.seekToEnd()
        try h.write(contentsOf: line)
        try h.synchronize()
    }

    /// Reads every complete line. A half-written last line (crash mid-write) is skipped.
    public static func read(_ url: URL) throws -> [LedgerEvent] {
        let data = try Data(contentsOf: url)
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(LedgerEvent.self, from: Data($0)) }
    }

    public static func lastStep(in events: [LedgerEvent]) -> [String: LedgerStep] {
        var m: [String: LedgerStep] = [:]
        for e in events { m[e.id ?? e.file] = e.step }
        return m
    }

    /// How many distinct files in this import reached the Mac, out of all its files.
    public static func copiedCount(_ url: URL) throws -> (copied: Int, total: Int) {
        let last = lastStep(in: try read(url))
        let done: Set<LedgerStep> = [.checked_on_mac, .already_on_mac, .gone_from_phone]
        return (last.values.filter { done.contains($0) }.count, last.count)
    }

    /// Closes an unfinished import: one `dismissed` event for each file whose last step is open.
    public static func dismiss(_ url: URL, now: Date = Date()) throws {
        var last: [String: LedgerEvent] = [:]
        var order: [String] = []
        for e in try read(url) {
            let key = e.id ?? e.file
            if last[key] == nil { order.append(key) }
            last[key] = e
        }
        let ledger = Ledger(existing: url)
        for key in order where last[key]!.step.isOpen {
            let e = last[key]!
            try ledger.append(LedgerEvent(t: now, file: e.file, step: .dismissed, id: e.id))
        }
    }

    public static func unfinished(in folder: URL) throws -> [URL] {
        // A ledger that cannot be read is skipped, so it cannot hide the others. It is never treated as finished.
        try ledgers(in: folder).filter { url in
            guard let events = try? read(url) else { return false }
            return lastStep(in: events).values.contains { $0.isOpen }
        }
    }

    public static func deleteOlderThan(days: Int, in folder: URL, now: Date) throws {
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        for url in try ledgers(in: folder) {
            // A ledger whose date cannot be read is kept, and so is one that cannot be removed. The rest are still checked.
            guard let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { continue }
            if modified < cutoff { try? FileManager.default.removeItem(at: url) }
        }
    }

    private static func ledgers(in folder: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
            .filter { $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
