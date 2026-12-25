import XCTest
@testable import port_pulse

@MainActor
final class StopControllerTests: XCTestCase {
    private let world = World()
    private let server = RunningProcess.fake(500)
    private var settings: AppSettings!
    private var monitor: PortMonitor!
    private var stop: StopController!
    private var elapsed = Duration.zero

    override func setUp() async throws {
        world.run(server, on: 3000)
        settings = AppSettings(defaults: temporaryDefaults())
        monitor = PortMonitor(settings: settings, table: world.table)
        let start = ContinuousClock.now
        stop = StopController(settings: settings, monitor: monitor, stopper: world.stopper) { [unowned self] in start + elapsed }
        await check()
    }

    func testSendsNothingUntilConfirmed() async {
        XCTAssertEqual(monitor.holders.map(\.process), [server])
        stop.ask(toStop: server, with: .terminate)
        stop.cancel()
        stop.confirm()
        stop.ask(toStop: server, with: .terminate)
        stop.menuDidClose()
        stop.confirm()
        XCTAssertEqual(world.signals, [])
    }

    func testReportsThatItStopped() async {
        confirmStop()
        XCTAssertEqual(stop.message, "Stopping node…")
        world.end(500)
        await check()
        XCTAssertEqual(stop.message, "Stopped node.")
        XCTAssertNil(stop.stopping)
        XCTAssertEqual(world.signals.count, 1)
    }

    func testOffersForceQuitOnlyAfterAWhileAndAsksAgain() async {
        confirmStop()
        elapsed = .seconds(2)
        await check()
        XCTAssertEqual(stop.message, "node has not stopped yet.")
        XCTAssertFalse(stop.canForceQuit)
        elapsed = .seconds(10)
        await check()
        XCTAssertTrue(stop.canForceQuit)
        XCTAssertEqual(world.signals.count, 1, "never sends a second signal by itself")

        stop.ask(toStop: server, with: .kill)
        XCTAssertEqual(world.signals.count, 1)
        elapsed = .zero // scans use the real clock, and must not seem older than this signal
        stop.confirm()
        XCTAssertEqual(world.signals.map(\.number), [SIGTERM, SIGKILL])
        world.end(500)
        await check()
        XCTAssertEqual(stop.message, "Stopped node.")
    }

    func testASlowServerCanStillStopByItself() async {
        confirmStop()
        elapsed = .seconds(30)
        await check()
        XCTAssertTrue(stop.canForceQuit)
        world.end(500)
        await check()
        XCTAssertEqual(stop.message, "Stopped node.")
        XCTAssertFalse(stop.canForceQuit)
    }

    func testReportsARestartWithoutStoppingItAgain() async {
        confirmStop()
        world.end(500)
        await check()
        world.run(.fake(501), on: 3000)
        await check()
        XCTAssertEqual(stop.message, "node started again (pid 501).")
        XCTAssertEqual(world.signals.map(\.pid), [500])
    }

    func testReportsAnotherProgramOnThePort() async {
        confirmStop()
        world.end(500)
        world.run(.fake(501, name: "ruby", path: "/opt/ruby"), on: 3000)
        await check()
        XCTAssertEqual(stop.message, "Port 3000 is now used by ruby (pid 501).")
    }

    func testReportsWorkersThatSurvive() async {
        world.run(.fake(501, parent: 500), on: 3000)
        world.run(.fake(502, parent: 500), on: 3000)
        await check()
        XCTAssertEqual(monitor.holders.map(\.workers), [2])
        confirmStop()
        world.end(500)
        await check()
        XCTAssertEqual(stop.message, "Stopped node. 2 other processes still use the port.")
        XCTAssertEqual(world.signals.map(\.pid), [500])
    }

    func testReportsAProcessThatOnlyClosedThePort() async {
        confirmStop()
        world.listeners = [:]
        await check()
        XCTAssertEqual(stop.message, "node no longer uses port 3000.")
    }

    func testAChangedProcessIsLeftAlone() async {
        stop.ask(toStop: server, with: .terminate)
        world.end(500)
        world.run(.fake(501), on: 3000)
        stop.confirm()
        XCTAssertEqual(stop.message, "It changed, so nothing was stopped.")
        XCTAssertEqual(world.signals, [])
    }

    func testTheQuestionGoesAwayWithTheProcess() async {
        stop.ask(toStop: server, with: .terminate)
        world.end(500)
        await check()
        XCTAssertNil(stop.confirmation)
        XCTAssertEqual(stop.message, "node (pid 500) no longer uses port 3000.")
    }

    func testChangingThePortDropsEverything() async {
        confirmStop()
        elapsed = .seconds(12)
        await check()
        stop.ask(toStop: server, with: .kill)
        settings.port = 4000
        XCTAssertNil(stop.confirmation)
        XCTAssertNil(stop.stopping)
        XCTAssertNil(stop.message)
        stop.confirm()
        XCTAssertEqual(world.signals.count, 1)
    }

    // A scan that began before the signal may finish after it, and must not decide the outcome.
    func testIgnoresAScanThatStartedBeforeTheSignal() async {
        let old = PortScan(port: 3000, table: world.table, startedAt: .now - .seconds(60))
        confirmStop()
        world.end(500)
        monitor.onScan?(old)
        XCTAssertEqual(stop.message, "Stopping node…")
    }

    private func confirmStop() {
        stop.ask(toStop: server, with: .terminate)
        stop.confirm()
    }

    /// Runs a check that starts now, and waits for it.
    private func check() async {
        let forward = monitor.onScan
        var isDone = false
        monitor.onScan = { forward?($0); isDone = true }
        monitor.check()
        await waitUntil { isDone && !self.monitor.isChecking }
        monitor.onScan = forward
    }
}
