import XCTest
@testable import port_pulse

final class PortMonitorTests: XCTestCase {
    func testDefaults() {
        let monitor = PortMonitor()
        XCTAssertEqual(monitor.portNum, 3000)
        XCTAssertEqual(monitor.checkInterval, 2.0)
        XCTAssertEqual(monitor.portStatusCode, "UNKNOWN")
        XCTAssertNil(monitor.timer)
    }

    func testStartAndStopMonitoring() {
        let monitor = PortMonitor()
        monitor.checkInterval = 60
        monitor.startMonitoring()
        XCTAssertEqual(monitor.timer?.isValid, true)
        XCTAssertEqual(monitor.timer?.timeInterval, 60)

        let timer = monitor.timer
        monitor.stopMonitoring()
        XCTAssertNil(monitor.timer)
        XCTAssertEqual(timer?.isValid, false)
    }

    func testClosedPortIsIdle() {
        let monitor = PortMonitor()
        // Every check passes through IDLE first, so also make sure it never becomes RUNNING.
        let running = expectation(description: "RUNNING")
        running.isInverted = true
        let subscription = monitor.$portStatusCode.sink { if $0 == "RUNNING" { running.fulfill() } }
        expect(monitor, toReach: "IDLE") { monitor.checkPortStatus(port: 1) }
        wait(for: [running], timeout: 1)
        subscription.cancel()
    }

    // The sandboxed test host cannot listen, so the server is started outside: see ci.yml.
    func testListeningPortIsRunning() throws {
        guard let port = ProcessInfo.processInfo.environment["DEMO_PORT"].flatMap(UInt16.init) else {
            throw XCTSkip("Set TEST_RUNNER_DEMO_PORT to a port with a server on 127.0.0.1")
        }
        let monitor = PortMonitor()
        expect(monitor, toReach: "RUNNING") { monitor.checkPortStatus(port: port) }
    }

    private func expect(_ monitor: PortMonitor, toReach status: String, after action: () -> Void) {
        let reached = expectation(description: status)
        reached.assertForOverFulfill = false
        let subscription = monitor.$portStatusCode.sink { if $0 == status { reached.fulfill() } }
        action()
        wait(for: [reached], timeout: 5)
        subscription.cancel()
    }
}
