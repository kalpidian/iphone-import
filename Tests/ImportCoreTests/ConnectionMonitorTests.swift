import Foundation
import Testing
@testable import ImportCore

private let t0 = Date(timeIntervalSince1970: 0)
private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
private func files(_ n: Int) -> [RawFile] { (0..<n).map { jpg("IMG_\($0)") } }
private func opens(_ a: [MonitorAction]) -> Int { a.filter { $0 == .openSession }.count }

@Test func itemsOnFailedSessionMeanConnected() {
    var m = ConnectionMonitor()
    _ = m.handle(.found(name: "iPhone"), now: at(0))
    _ = m.handle(.sessionOpened(error: -9943), now: at(0))
    let a = m.handle(.itemsAdded(files(2358)), now: at(0.2))
    #expect(m.state == .listing(count: 2358))
    #expect(a == [.deliver(files(2358))])
}

@Test func lockedFlagIsIgnoredWhenItemsArrive() {
    var m = ConnectionMonitor()
    _ = m.handle(.found(name: "iPhone"), now: at(0))
    _ = m.handle(.itemsAdded(files(3)), now: at(0.1))
    _ = m.handle(.lockedFlag(true), now: at(0.2))
    #expect(m.state == .listing(count: 3))
}

@Test func retriesEvery5sUntilItemsArrive() {
    var m = ConnectionMonitor()
    var n = opens(m.handle(.found(name: "iPhone"), now: at(0)))
    for k in 0..<3 {
        let t = Double(k) * 5
        _ = m.handle(.sessionOpened(error: -9943), now: at(t))
        n += opens(m.tick(now: at(t + 4.9)))
        n += opens(m.tick(now: at(t + 5)))
    }
    _ = m.handle(.itemsAdded(files(1)), now: at(15.1))
    n += opens(m.tick(now: at(20)))
    #expect(n == 4)
}

@Test func showsLockedAfter12FailedRetries() {
    var m = ConnectionMonitor()
    _ = m.handle(.found(name: "iPhone"), now: at(0))
    for k in 0...12 {
        let t = Double(k) * 5
        _ = m.handle(.sessionOpened(error: -9943), now: at(t))
        _ = m.tick(now: at(t + 5))
    }
    #expect(m.state == .locked)
}

@Test func readyWhenCountStableFor2s() {
    var m = ConnectionMonitor()
    _ = m.handle(.found(name: "iPhone"), now: at(0))
    _ = m.handle(.itemsAdded(files(5)), now: at(1))
    _ = m.tick(now: at(2.9))
    #expect(m.state == .listing(count: 5))
    _ = m.tick(now: at(3))
    #expect(m.state == .ready(count: 5))
}

@Test func completeFlagDuringFailedSessionDoesNotEndListing() {
    var m = ConnectionMonitor()
    _ = m.handle(.found(name: "iPhone"), now: at(0))
    _ = m.handle(.sessionOpened(error: -9943), now: at(0))
    _ = m.handle(.catalogCompleteFlag, now: at(0.1))
    #expect(m.state == .connecting(attempt: 1))
    #expect(opens(m.tick(now: at(5))) == 1)
}

@Test func removedMeansReconnecting() {
    var m = ConnectionMonitor()
    _ = m.handle(.found(name: "iPhone"), now: at(0))
    _ = m.handle(.itemsAdded(files(5)), now: at(1))
    _ = m.handle(.removed, now: at(2))
    #expect(m.state == .reconnecting)
}
