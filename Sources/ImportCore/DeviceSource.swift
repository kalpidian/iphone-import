import Foundation

/// What the phone layer reports, unchanged. ConnectionMonitor decides what it means.
public enum DeviceEvent: Sendable, Equatable {
    case found(name: String), removed
    case sessionOpened(error: Int?)
    case lockedFlag(Bool)
    case itemsAdded([RawFile]), catalogPercent(Int), catalogCompleteFlag
}

/// The phone, as the app sees it. ImageCaptureSource is the real one; tests use a fake.
public protocol DeviceSource: AnyObject, Sendable {
    var events: AsyncStream<DeviceEvent> { get }
    func openSession() async
    /// A stable id of the connected iPhone, or nil when it is not known. The delete step deletes nothing when this
    /// differs from the id at import start, or is nil.
    func deviceIdentity() async -> String?
    /// nil when the phone is not reachable.
    func list() async -> [RawFile]?
    /// `progress` receives bytes received so far for this file, while it copies.
    func download(_ file: RawFile, to url: URL, progress: @escaping @Sendable (Int64) -> Void) async throws
    /// Returns file name -> failure reason for each file the phone did not delete.
    func delete(_ files: [RawFile]) async -> [String: String]
}
