import Foundation
import Observation

/// Feeds the phone's events and a 0.5 s tick into ConnectionMonitor, carries out its actions,
/// and keeps the delivered files. Used by the app and by import-cli.
@MainActor @Observable public final class PhoneSession {
    public private(set) var state: ConnectionState = .noPhone
    public private(set) var deviceName: String?
    public private(set) var files: [RawFile] = []

    public let source: DeviceSource
    private var monitor = ConnectionMonitor()
    private var tasks: [Task<Void, Never>] = []

    public init(source: DeviceSource) { self.source = source }

    public func start() {
        tasks.append(Task { [weak self] in
            guard let events = self?.source.events else { return }
            for await e in events { self?.apply(e) }
        })
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self else { return }
                self.perform(self.monitor.tick(now: Date()))
                self.state = self.monitor.state
            }
        })
    }

    public func stop() { tasks.forEach { $0.cancel() } }

    private func apply(_ e: DeviceEvent) {
        if case .found(let name) = e { deviceName = name; files = [] }
        if case .removed = e { files = [] }
        perform(monitor.handle(e, now: Date()))
        state = monitor.state
    }

    private func perform(_ actions: [MonitorAction]) {
        for a in actions {
            switch a {
            case .openSession: Task { await source.openSession() }
            case .deliver(let new): files.append(contentsOf: new)
            }
        }
    }
}
