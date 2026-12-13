import Foundation

public enum ConnectionState: Equatable, Sendable {
    case noPhone, connecting(attempt: Int), locked, listing(count: Int), ready(count: Int), reconnecting
}

public enum MonitorAction: Equatable, Sendable {
    case openSession
    case deliver([RawFile])
}

/// Decides the connection state from evidence (did items arrive, did the count stop growing),
/// never from the framework's lock, failure or complete flags. Spec 7.3.
public struct ConnectionMonitor: Sendable {
    public let retryEvery: TimeInterval
    public let maxRetries: Int
    public let stableFor: TimeInterval
    public private(set) var state: ConnectionState = .noPhone

    private var count = 0
    private var attempt = 0
    private var nextRetryAt: Date?
    private var lastGrowth: Date?

    public init(retryEvery: TimeInterval = 5, maxRetries: Int = 12, stableFor: TimeInterval = 2) {
        self.retryEvery = retryEvery; self.maxRetries = maxRetries; self.stableFor = stableFor
    }

    public mutating func handle(_ event: DeviceEvent, now: Date) -> [MonitorAction] {
        switch event {
        case .found:
            count = 0; attempt = 1; nextRetryAt = nil; lastGrowth = nil
            state = .connecting(attempt: 1)
            return [.openSession]
        case .sessionOpened(let error):
            guard count == 0 else { return [] }          // data already arrived: connected
            if error == nil { state = .listing(count: 0); return [] }
            if attempt > maxRetries { state = .locked; nextRetryAt = nil }
            else { nextRetryAt = now.addingTimeInterval(retryEvery) }
            return []
        case .itemsAdded(let files):
            guard !files.isEmpty else { return [] }
            count += files.count; lastGrowth = now; nextRetryAt = nil
            state = .listing(count: count)
            return [.deliver(files)]
        case .catalogPercent(let p):
            if p >= 100, count > 0 { state = .ready(count: count) }
            return []
        case .removed:
            count = 0; nextRetryAt = nil; lastGrowth = nil
            state = .reconnecting
            return []
        case .lockedFlag, .catalogCompleteFlag:
            return []                                    // not trusted (spike runs 1-3, R1)
        }
    }

    public mutating func tick(now: Date) -> [MonitorAction] {
        if let due = nextRetryAt, now >= due, count == 0 {
            attempt += 1; nextRetryAt = nil
            state = .connecting(attempt: attempt)
            return [.openSession]
        }
        if case .listing(let n) = state, n > 0, let g = lastGrowth, now.timeIntervalSince(g) >= stableFor {
            state = .ready(count: n)
        }
        return []
    }
}
