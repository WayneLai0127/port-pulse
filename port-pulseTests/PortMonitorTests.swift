import Combine
import XCTest
@testable import port_pulse

@MainActor
final class PortMonitorTests: XCTestCase {
    private let ports = Ports([3000])
    private var settings: AppSettings!
    private var monitor: PortMonitor!

    override func setUp() async throws {
        settings = AppSettings(defaults: temporaryDefaults())
        monitor = PortMonitor(settings: settings, table: ports.table)
    }

    override func tearDown() async throws {
        monitor.stop()
    }

    func testStatusFollowsTheScan() async {
        XCTAssertNil(monitor.status)
        monitor.check()
        await waitUntil { self.monitor.status == .running }
        ports.value = []
        monitor.check()
        await waitUntil { self.monitor.status == .idle }
        ports.value = nil
        monitor.check()
        await waitUntil { self.monitor.status == .unknown }
    }

    // The menu bar icon used to flicker because every check reported IDLE before RUNNING.
    func testRepeatedChecksDoNotTouchAnUnchangedStatus() async {
        monitor.check()
        await waitUntil { self.monitor.status == .running }

        var published: [PortStatus?] = []
        let subscription = monitor.$status.dropFirst().sink { published.append($0) }
        for scans in 2...6 {
            monitor.check()
            await waitUntil { self.ports.reads >= scans && !self.monitor.isChecking }
        }
        subscription.cancel()
        XCTAssertEqual(published, [])
    }

    func testKeepsCheckingUntilStopped() async {
        settings.interval = 1
        monitor.start()
        await waitUntil { self.ports.reads >= 3 } // one at once, then the timer
        monitor.stop()
        XCTAssertFalse(monitor.isMonitoring)

        await waitUntil { !self.monitor.isChecking }
        let reads = ports.reads
        try? await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(ports.reads, reads)
    }

    func testChangingThePortChecksItAtOnce() async {
        ports.value = [8080]
        settings.interval = 60
        monitor.start()
        await waitUntil { self.monitor.status == .idle }
        settings.port = 8080
        await waitUntil { self.monitor.status == .running }
    }

    func testChangingTheIntervalTakesEffectAtOnce() async {
        settings.interval = 60
        monitor.start()
        await waitUntil { self.monitor.status == .running }
        let reads = ports.reads
        settings.interval = 1
        await waitUntil { self.ports.reads >= reads + 2 }
    }
}

extension XCTestCase {
    @MainActor
    func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<1000 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }
}

/// What the fake scan returns, readable from its background thread. Counts how often it was read.
final class Ports: @unchecked Sendable {
    private let lock = NSLock()
    private var ports: Set<UInt16>?
    private var count = 0
    init(_ ports: Set<UInt16>?) { self.ports = ports }
    var value: Set<UInt16>? {
        get { lock.withLock { count += 1; return ports } }
        set { lock.withLock { ports = newValue } }
    }
    var table: ProcessTable {
        ProcessTable(
            listeners: { self.value.map { ports in Dictionary(uniqueKeysWithValues: ports.map { ($0, [99]) }) } },
            process: { _ in nil }
        )
    }
    var reads: Int { lock.withLock { count } }
}
