import Foundation
@preconcurrency import ImageCaptureCore

/// The real phone. Maps ImageCaptureCore delegate calls to DeviceEvents, unchanged.
/// It makes no decisions: ConnectionMonitor decides what the events mean.
public final class ImageCaptureSource: NSObject, DeviceSource, ICDeviceBrowserDelegate, ICCameraDeviceDelegate, @unchecked Sendable {
    public let events: AsyncStream<DeviceEvent>
    private let continuation: AsyncStream<DeviceEvent>.Continuation
    private let browser = ICDeviceBrowser()
    private var camera: ICCameraDevice?
    private var byId: [String: ICCameraFile] = [:]
    private var pending: [UUID: OnceThrowing] = [:]   // in-flight downloads, failed if the phone goes away
    private var thumbWaiters: [String: [CheckedContinuation<CGImage?, Never>]] = [:]

    public override init() {
        (events, continuation) = AsyncStream.makeStream(of: DeviceEvent.self)
        super.init()
    }

    /// Starts looking for a phone. Call once, on the main thread.
    public func start() {
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue:
            ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue)!
        browser.start()
    }

    public func openSession() async {
        await MainActor.run { camera?.requestOpenSession() }
    }

    /// ImageCaptureCore's persistent id of the connected camera. nil when no phone is connected or it gives none.
    public func deviceIdentity() async -> String? {
        await MainActor.run { camera?.persistentIDString }
    }

    public func list() async -> [RawFile]? {
        await MainActor.run {
            guard camera != nil else { return nil }
            let files = (camera?.mediaFiles ?? []).compactMap { $0 as? ICCameraFile }
            index(files)
            return files.map(Self.raw)
        }
    }

    public func download(_ file: RawFile, to url: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let once = OnceThrowing(c)
            DispatchQueue.main.async {
                guard let item = self.byId[file.id] else {
                    once.fail(SourceError("\(file.name) is no longer on the iPhone")); return
                }
                let key = UUID()
                self.pending[key] = once
                let options: [ICDownloadOption: Any] = [
                    .downloadsDirectoryURL: url.deletingLastPathComponent(),
                    .saveAsFilename: url.lastPathComponent,
                    .overwrite: true,
                ]
                let watch = ObservationBox()
                let p = item.requestDownload(options: options) { @Sendable _, error in
                    watch.stop()
                    DispatchQueue.main.async { self.pending[key] = nil }
                    if let error { once.fail(error) } else { once.succeed() }
                }
                guard let p else {
                    self.pending[key] = nil
                    once.fail(SourceError("the iPhone refused to send \(file.name)")); return
                }
                let size = file.size
                watch.keep(p.observe(\.fractionCompleted) { pr, _ in progress(Int64.progressBytes(fraction: pr.fractionCompleted, of: size)) })
            }
        }
    }

    public func delete(_ files: [RawFile]) async -> [String: String] {
        await withCheckedContinuation { (c: CheckedContinuation<[String: String], Never>) in
            let once = OnceValue(c)
            DispatchQueue.main.async {
                let items = files.compactMap { self.byId[$0.id] }
                guard let cam = self.camera, !items.isEmpty else {
                    once.succeed(Dictionary(files.map { ($0.name, "iPhone not connected") }, uniquingKeysWith: { a, _ in a })); return
                }
                let box = FailureBox()
                let progress = cam.requestDeleteFiles(items, deleteFailed: { @Sendable failures in
                    for (code, item) in failures { box.set(item.name ?? "?", Self.reason(code)) }
                }, completion: { @Sendable _, error in
                    if let error { for f in files { box.setIfMissing(f.name, error.localizedDescription) } }
                    once.succeed(box.value)
                })
                if progress == nil {
                    once.succeed(Dictionary(files.map { ($0.name, "the iPhone refused the delete") }, uniquingKeysWith: { a, _ in a }))
                }
            }
        }
    }

    /// Small preview for one file. Requested only for tiles on screen.
    public func thumbnail(for id: String) async -> CGImage? {
        await withCheckedContinuation { (c: CheckedContinuation<CGImage?, Never>) in
            DispatchQueue.main.async {
                guard let item = self.byId[id] else { c.resume(returning: nil); return }
                if let t = item.thumbnail { c.resume(returning: t); return }
                self.thumbWaiters[id, default: []].append(c)
                if self.thumbWaiters[id]!.count == 1 { item.requestThumbnail() }
            }
        }
    }

    // MARK: mapping

    private func index(_ files: [ICCameraFile]) {
        for f in files {
            byId[Self.id(f)] = f
            for s in f.sidecarFiles ?? [] { if let sf = s as? ICCameraFile { byId[Self.id(sf)] = sf } }
        }
    }

    /// Unique per file within a session: the PTP object handle, plus folder and name for readability.
    /// Names repeat on real phones (run R1), handles do not.
    static func id(_ f: ICCameraFile) -> String {
        (f.parentFolder?.name ?? "") + "/" + (f.name ?? "") + "#" + String(f.ptpObjectHandle)
    }

    static func raw(_ f: ICCameraFile) -> RawFile {
        RawFile(id: id(f), name: f.name ?? "", uti: f.uti ?? "", size: f.fileSize,
                created: f.creationDate ?? f.modificationDate ?? .distantPast,
                duration: f.duration > 0 ? f.duration : nil,
                sidecars: (f.sidecarFiles ?? []).compactMap { $0 as? ICCameraFile }.map(raw))
    }

    static func reason(_ code: ICDeleteError) -> String {
        switch code {
        case .deviceMissing: "iPhone not connected"
        case .readOnly: "iPhone did not allow the delete (locked or read-only)"
        case .fileMissing: "file is no longer on the iPhone"
        case .canceled: "delete was cancelled"
        default: "iPhone refused the delete (\(code.rawValue))"
        }
    }

    // MARK: browser delegate

    public func deviceBrowser(_ b: ICDeviceBrowser, didAdd d: ICDevice, moreComing: Bool) {
        guard let cam = d as? ICCameraDevice, camera == nil else { return }
        camera = cam
        cam.delegate = self
        continuation.yield(.found(name: cam.name ?? "iPhone"))
        continuation.yield(.lockedFlag(cam.isLocked))
    }

    public func deviceBrowser(_ b: ICDeviceBrowser, didRemove d: ICDevice, moreGoing: Bool) {
        guard d === camera else { return }
        camera = nil; byId = [:]
        let lost = pending.values; pending = [:]
        lost.forEach { $0.fail(SourceError("iPhone disconnected during the copy")) }
        let waiting = thumbWaiters.values.flatMap { $0 }; thumbWaiters = [:]
        waiting.forEach { $0.resume(returning: nil) }
        continuation.yield(.removed)
    }

    // MARK: device delegate

    public func device(_ d: ICDevice, didOpenSessionWithError error: Error?) {
        continuation.yield(.sessionOpened(error: (error as NSError?)?.code))
    }

    public func cameraDevice(_ c: ICCameraDevice, didAdd items: [ICCameraItem]) {
        let files = items.compactMap { $0 as? ICCameraFile }
        index(files)
        continuation.yield(.itemsAdded(files.map(Self.raw)))
        continuation.yield(.catalogPercent(Int(c.contentCatalogPercentCompleted)))
    }

    public func deviceDidBecomeReady(withCompleteContentCatalog d: ICCameraDevice) {
        continuation.yield(.catalogCompleteFlag)
    }

    public func cameraDeviceDidEnableAccessRestriction(_ d: ICDevice) { continuation.yield(.lockedFlag(true)) }
    public func cameraDeviceDidRemoveAccessRestriction(_ d: ICDevice) { continuation.yield(.lockedFlag(false)) }

    public func didRemove(_ d: ICDevice) {}
    public func device(_ d: ICDevice, didCloseSessionWithError error: Error?) {}
    public func device(_ d: ICDevice, didEncounterError error: Error?) {}
    public func cameraDevice(_ c: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    public func cameraDevice(_ c: ICCameraDevice, didReceiveThumbnail t: CGImage?, for i: ICCameraItem, error: Error?) {
        guard let f = i as? ICCameraFile, let waiters = thumbWaiters.removeValue(forKey: Self.id(f)) else { return }
        waiters.forEach { $0.resume(returning: t) }
    }
    public func cameraDevice(_ c: ICCameraDevice, didReceiveMetadata m: [AnyHashable: Any]?, for i: ICCameraItem, error: Error?) {}
    public func cameraDevice(_ c: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    public func cameraDeviceDidChangeCapability(_ c: ICCameraDevice) {}
    public func cameraDevice(_ c: ICCameraDevice, didReceivePTPEvent e: Data) {}
}

/// Resumes a continuation once; later calls are ignored (no double-resume trap).
final class OnceThrowing: @unchecked Sendable {
    private let lock = NSLock()
    private var c: CheckedContinuation<Void, Error>?
    init(_ c: CheckedContinuation<Void, Error>) { self.c = c }
    func succeed() { lock.withLock { c?.resume(); c = nil } }
    func fail(_ e: Error) { lock.withLock { c?.resume(throwing: e); c = nil } }
}

final class OnceValue<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var c: CheckedContinuation<T, Never>?
    init(_ c: CheckedContinuation<T, Never>) { self.c = c }
    func succeed(_ v: T) { lock.withLock { c?.resume(returning: v); c = nil } }
}

/// Holds a KVO observation until the download finishes.
final class ObservationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var o: NSKeyValueObservation?
    func keep(_ obs: NSKeyValueObservation) { lock.withLock { o = obs } }
    func stop() { lock.withLock { o?.invalidate(); o = nil } }
}

/// Collects per-file delete failures from callbacks that may run on any thread.
final class FailureBox: @unchecked Sendable {
    private let lock = NSLock()
    private var m: [String: String] = [:]
    func set(_ k: String, _ v: String) { lock.withLock { m[k] = v } }
    func setIfMissing(_ k: String, _ v: String) { lock.withLock { if m[k] == nil { m[k] = v } } }
    var value: [String: String] { lock.withLock { m } }
}

struct SourceError: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}
