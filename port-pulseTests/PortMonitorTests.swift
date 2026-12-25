import Combine
import XCTest
@testable import port_pulse

@MainActor
final class PortMonitorTests: XCTestCase {
    func testDefaults() {
        let monitor = PortMonitor { [] }
        XCTAssertEqual(monitor.port, 3000)
        XCTAssertEqual(monitor.interval, 5)
        XCTAssertEqual(monitor.status, .unknown)
        XCTAssertFalse(monitor.isMonitoring)
    }

    func testStatusFollowsTheScan() async {
        let ports = Ports([3000])
        let monitor = PortMonitor { ports.value }
        await check(monitor, becomes: .running)
        ports.value = []
        await check(monitor, becomes: .idle)
        ports.value = nil
        await check(monitor, becomes: .unknown)
    }

    // The menu bar icon used to flicker because every check reported IDLE before RUNNING.
    func testRepeatedChecksDoNotTouchAnUnchangedStatus() async {
        let monitor = PortMonitor { [3000] }
        await check(monitor, becomes: .running)

        var published: [PortStatus] = []
        let subscription = monitor.$status.dropFirst().sink { published.append($0) }
        for _ in 0..<5 {
            monitor.check()
            try? await Task.sleep(for: .milliseconds(30))
        }
        subscription.cancel()
        XCTAssertEqual(published, [])
    }

    func testStartChecksAtOnceAndStopEndsIt() async {
        let monitor = PortMonitor { [3000] }
        let running = expectation(description: "running")
        let subscription = monitor.$status.sink { if $0 == .running { running.fulfill() } }
        monitor.start()
        XCTAssertTrue(monitor.isMonitoring)
        await fulfillment(of: [running], timeout: 2)
        monitor.stop()
        XCTAssertFalse(monitor.isMonitoring)
        subscription.cancel()
    }

    func testChangingThePortChecksItAtOnce() async {
        let monitor = PortMonitor { [8080] }
        await check(monitor, becomes: .idle)
        let running = expectation(description: "running")
        let subscription = monitor.$status.sink { if $0 == .running { running.fulfill() } }
        XCTAssertTrue(monitor.setPort("8080"))
        await fulfillment(of: [running], timeout: 2)
        subscription.cancel()
    }

    func testRejectsInvalidPorts() {
        let monitor = PortMonitor { [] }
        for text in ["", "0", "-1", "65536", "80a", "3 000"] {
            XCTAssertFalse(monitor.setPort(text), text)
            XCTAssertEqual(monitor.port, 3000)
        }
        XCTAssertTrue(monitor.setPort("65535"))
        XCTAssertEqual(monitor.port, 65535)
    }

    func testRejectsInvalidIntervals() {
        let monitor = PortMonitor { [] }
        for text in ["", "0", "0.5", "-5", "3601", "nan", "inf", "abc"] {
            XCTAssertFalse(monitor.setInterval(text), text)
            XCTAssertEqual(monitor.interval, 5)
        }
        XCTAssertTrue(monitor.setInterval("1.5"))
        XCTAssertEqual(monitor.interval, 1.5)
    }

    private func check(_ monitor: PortMonitor, becomes status: PortStatus) async {
        let reached = expectation(description: status.rawValue)
        reached.assertForOverFulfill = false
        let subscription = monitor.$status.sink { if $0 == status { reached.fulfill() } }
        monitor.check()
        await fulfillment(of: [reached], timeout: 2)
        subscription.cancel()
        await Task.yield()
        XCTAssertEqual(monitor.status, status)
    }
}

/// What the fake scan returns, readable from its background thread.
final class Ports: @unchecked Sendable {
    private let lock = NSLock()
    private var ports: Set<UInt16>?
    init(_ ports: Set<UInt16>?) { self.ports = ports }
    var value: Set<UInt16>? {
        get { lock.withLock { ports } }
        set { lock.withLock { ports = newValue } }
    }
}
