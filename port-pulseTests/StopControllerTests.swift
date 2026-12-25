import XCTest
@testable import port_pulse

@MainActor
final class StopControllerTests: XCTestCase {
    private let world = World()
    private let server = RunningProcess.fake(500)
    private var settings: AppSettings!
    private var monitor: PortMonitor!
    private var stop: StopController!
    private let clock = TestClock()

    override func setUp() async throws {
        world.run(server, on: 3000)
        settings = AppSettings(defaults: temporaryDefaults())
        monitor = PortMonitor(settings: settings, table: world.table) { [clock] in clock.now() }
        stop = StopController(settings: settings, monitor: monitor, stopper: world.stopper)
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
        await check()
        XCTAssertEqual(stop.message, "Stopping node…")
        clock.advance(by: .seconds(2))
        await check()
        XCTAssertEqual(stop.message, "node has not stopped yet.")
        XCTAssertFalse(stop.canForceQuit)
        clock.advance(by: .seconds(8))
        await check()
        XCTAssertTrue(stop.canForceQuit)
        XCTAssertEqual(world.signals.count, 1, "never sends a second signal by itself")

        stop.ask(toStop: server, with: .kill)
        XCTAssertEqual(world.signals.count, 1)
        stop.confirm()
        XCTAssertEqual(world.signals.map(\.number), [SIGTERM, SIGKILL])
        world.end(500)
        await check()
        XCTAssertEqual(stop.message, "Stopped node.")
    }

    func testASlowServerCanStillStopByItself() async {
        confirmStop()
        clock.advance(by: .seconds(30))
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

    func testOnlyAPromptNewcomerCountsAsARestart() async {
        for (wait, message) in [(14, "node started again (pid 501)."), (16, "Stopped node.")] {
            world.end(501)
            world.run(server, on: 3000)
            await check()
            confirmStop()
            world.end(500)
            clock.advance(by: .seconds(wait))
            await check()
            world.run(.fake(501), on: 3000)
            await check()
            XCTAssertEqual(stop.message, message, "after \(wait) s")
        }
    }

    // It can exit between the scan and the look at the process itself.
    func testDoesNotCountTheStoppedProcessAsAnotherOne() async {
        confirmStop()
        let scan = PortScan(port: 3000, table: world.table, startedAt: clock.now())
        world.end(500)
        monitor.onScan?(scan)
        XCTAssertEqual(stop.message, "Stopped node.")
    }

    func testReportsAnotherProgramInTheSameProcess() async {
        confirmStop()
        world.run(.fake(500, name: "ruby", path: "/opt/ruby"), on: 3000)
        await check()
        XCTAssertEqual(stop.message, "Port 3000 is now used by ruby (pid 500).")
    }

    func testStopsWaitingAfterFiveMinutes() async {
        confirmStop()
        clock.advance(by: .seconds(300))
        await check()
        XCTAssertNil(stop.stopping)
        XCTAssertNil(stop.message)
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

    // A new row above would move the Stop button to where something else was.
    func testTheQuestionGoesAwayWhenTheRowsChange() async {
        stop.ask(toStop: server, with: .terminate)
        await check()
        XCTAssertNotNil(stop.confirmation)
        world.run(.fake(400), on: 3000)
        await check()
        XCTAssertNil(stop.confirmation)
        XCTAssertEqual(stop.message, "What uses port 3000 has changed, so nothing was stopped.")
    }

    func testTheQuestionGoesAwayWhenTheListCannotBeRead() async {
        stop.ask(toStop: server, with: .terminate)
        world.listeners = nil
        await check()
        XCTAssertNil(stop.confirmation)
    }

    func testChangingThePortDropsEverything() async {
        confirmStop()
        clock.advance(by: .seconds(12))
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
        let old = PortScan(port: 3000, table: world.table, startedAt: clock.now())
        confirmStop()
        world.end(500)
        monitor.onScan?(old)
        XCTAssertEqual(stop.message, "Stopping node…")
    }

    private func confirmStop() {
        stop.ask(toStop: server, with: .terminate)
        stop.confirm()
    }

    // The process keeps its pid and start time, so only its name and path tell.
    func testDropsTheQuestionWhenTheProcessBecomesAnotherProgram() async {
        stop.ask(toStop: server, with: .terminate)
        world.run(.fake(500, name: "ruby", path: "/opt/ruby"), on: 3000)
        await check()
        XCTAssertNil(stop.confirmation)
        XCTAssertEqual(stop.message, "node (pid 500) no longer uses port 3000.")
        XCTAssertEqual(world.signals, [])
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
