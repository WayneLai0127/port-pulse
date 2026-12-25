import XCTest
@testable import port_pulse

final class ProcessStopperTests: XCTestCase {
    private let world = World()
    private let server = RunningProcess.fake(500)

    override func setUp() {
        world.run(server, on: 3000)
    }

    private func stop(_ process: RunningProcess? = nil, with signal: ProcessStopper.Signal = .terminate) -> ProcessStopper.Result {
        world.stopper.stop(process ?? server, port: 3000, with: signal)
    }

    func testSignalsExactlyTheConfirmedProcess() {
        world.run(.fake(501), on: 3000)
        world.run(.fake(502), on: 4000)
        XCTAssertEqual(stop(), .sent(others: [501]))
        XCTAssertEqual(world.signals, [.init(pid: 500, number: SIGTERM)])
        XCTAssertEqual(stop(with: .kill), .sent(others: [501]))
        XCTAssertEqual(world.signals.last, .init(pid: 500, number: SIGKILL))
    }

    func testSendsNothingWhenTheProcessIsNoLongerTheConfirmedOne() {
        let changes: [(String, RunningProcess)] = [
            ("pid reused", .fake(500, startTime: 2)),
            ("another program in the same process", .fake(500, path: "/opt/other")),
            ("another name", .fake(500, name: "other")),
        ]
        for (label, changed) in changes {
            world.run(changed, on: 3000)
            XCTAssertEqual(stop(), .changed, label)
        }
        XCTAssertEqual(world.signals, [])
    }

    func testSendsNothingWhenItNoLongerListens() {
        world.listeners = [3000: [777], 4000: [500]]
        XCTAssertEqual(stop(), .changed)
        world.listeners = [:]
        XCTAssertEqual(stop(), .changed)
        world.listeners = nil
        XCTAssertEqual(stop(), .changed)
        XCTAssertEqual(world.signals, [])
    }

    func testRefusesProcessesItDependsOn() {
        world.run(.fake(getpid(), parent: 600), on: 3000)
        world.run(.fake(600, parent: 601), on: 3000)
        world.run(.fake(601), on: 3000)
        for pid in [-1, 0, 1, getpid(), 600, 601] {
            let process = RunningProcess.fake(pid)
            world.listeners?[3000]?.insert(pid)
            guard case .refused = stop(process) else { return XCTFail("\(pid) was not refused") }
        }
        XCTAssertEqual(world.signals, [])
    }

    func testRefusesOtherUsersProcesses() {
        for process in [RunningProcess.fake(500, user: 0), .fake(500, realUser: 0)] {
            world.run(process, on: 3000)
            XCTAssertEqual(stop(process), .refused("It belongs to another user."))
        }
        XCTAssertEqual(world.signals, [])
    }

    // The menu hides the button for these. The stopper must not rely on that.
    func testRefusesWhatTheRulesProtect() {
        let docker = RunningProcess.fake(500, name: "com.docker.backend", path: "/Applications/Docker.app/Contents/MacOS/com.docker.backend")
        for process in [docker, .fake(500, path: nil), .fake(500, name: "ssh", path: "/usr/bin/ssh")] {
            world.run(process, on: 3000)
            guard case .refused = stop(process) else { return XCTFail("\(process.name) was not refused") }
        }
        XCTAssertEqual(world.signals, [])
    }

    func testReportsFailedSignals() {
        world.sendResult = ESRCH
        XCTAssertEqual(stop(), .changed)
        world.sendResult = EPERM
        XCTAssertEqual(stop(), .failed(errno: EPERM))
    }
}

final class StopRuleTests: XCTestCase {
    private func reason(_ name: String, _ path: String?, port: UInt16 = 3000) -> String? {
        StopRule.reason(against: .fake(500, name: name, path: path), port: port)
    }

    func testAllowsDevServers() {
        XCTAssertNil(reason("node", "/opt/homebrew/Cellar/node/24.1.0/bin/node"))
        XCTAssertNil(reason("Python", "/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python"))
        XCTAssertNil(reason("ruby", "/usr/bin/ruby"))
        XCTAssertNil(reason("redis-server", "/opt/homebrew/bin/redis-server"))
        XCTAssertNil(reason("sshd-tool", "/opt/sshd-tool"))
    }

    func testProtectsContainersSSHAndMacOS() {
        let container = "Published by a container. Stop the container instead."
        XCTAssertEqual(reason("com.docker.backend", "/Applications/Docker.app/Contents/MacOS/com.docker.backend"), container)
        XCTAssertEqual(reason("OrbStack Helper", "/Applications/OrbStack.app/Contents/Frameworks/OrbStack Helper"), container)
        XCTAssertEqual(reason("limactl", "/opt/homebrew/bin/limactl"), container)
        XCTAssertEqual(reason("ssh", "/usr/bin/ssh"), "Forwarded over SSH. Close that connection instead.")
        XCTAssertNotNil(reason("autossh", "/opt/homebrew/bin/autossh"))
        XCTAssertNotNil(reason("ruby", "/System/Library/Frameworks/Ruby.framework/Versions/2.6/usr/bin/ruby"))
        XCTAssertEqual(reason("rapportd", "/usr/libexec/rapportd"), "Part of macOS.")
        let airPlay = "/System/Library/CoreServices/AirPlay Receiver.app/Contents/MacOS/AirPlay Receiver"
        XCTAssertEqual(reason("AirPlay Receiver", airPlay, port: 5000), "AirPlay Receiver. Turn it off in System Settings.")
        XCTAssertEqual(reason("AirPlay Receiver", airPlay, port: 3000), "Part of macOS.")
        XCTAssertNotNil(reason("node", nil))
    }
}

final class PortScanTests: XCTestCase {
    func testFoldsWorkersIntoTheTopmostHolder() {
        let world = World()
        world.run(.fake(10), on: nil) // a shell that does not listen
        world.run(.fake(20, parent: 10), on: 3000)
        world.run(.fake(21, parent: 20), on: 3000)
        world.run(.fake(22, parent: 21), on: 3000)
        world.run(.fake(30, parent: 10), on: 3000)
        world.run(.fake(40), on: 4000)

        let scan = PortScan(port: 3000, table: world.table, startedAt: .now)
        XCTAssertEqual(scan.holders.map(\.process.pid), [20, 30])
        XCTAssertEqual(scan.holders.map(\.workers), [2, 0])
        XCTAssertEqual(scan.status, .running)
        XCTAssertEqual(PortScan(port: 5000, table: world.table, startedAt: .now).status, .idle)
    }

    func testDemoTableHidesEverythingElse() {
        let world = World()
        world.run(.fake(10), on: nil)
        world.run(.fake(20, parent: 10), on: 3000)
        world.run(.fake(30), on: 3000)
        XCTAssertEqual(world.table.limited(toDescendantsOf: 10).listeners(), [3000: [20]])
        XCTAssertEqual(world.table.limited(toDescendantsOf: nil).listeners(), [:])
        XCTAssertEqual(world.table.limited(toDescendantsOf: 999).listeners(), [:])
    }

    /// Starts one real server, finds it and stops it. The table contains that child only, so nothing else can be signalled.
    func testFindsAndStopsARealProcess() throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        child.arguments = ["-l", "127.0.0.1", "0"]
        child.currentDirectoryURL = URL(fileURLWithPath: "/private/tmp")
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        let pid = child.processIdentifier
        let table = ProcessTable(
            listeners: { ListenerScanner.listeners()?.compactMapValues { $0.contains(pid) ? [pid] : nil } },
            process: { $0 == pid ? RunningProcess.read($0) : nil }
        )
        var port: UInt16?
        for _ in 0..<200 where port == nil {
            port = table.listeners()?.keys.first
            usleep(10_000)
        }
        let found = try XCTUnwrap(PortScan(port: XCTUnwrap(port), table: table, startedAt: .now).holders.first?.process)
        XCTAssertEqual(found.pid, pid)
        XCTAssertEqual(found.parent, getpid())
        XCTAssertEqual(found.name, "nc")
        XCTAssertEqual(found.path, "/usr/bin/nc")
        XCTAssertEqual(found.folder, "/private/tmp")

        XCTAssertEqual(try ProcessStopper(table: table).stop(found, port: XCTUnwrap(port), with: .terminate), .sent(others: []))
        child.waitUntilExit()
        XCTAssertEqual(child.terminationReason, .uncaughtSignal)
        XCTAssertEqual(child.terminationStatus, SIGTERM)
        XCTAssertNil(RunningProcess.read(pid))
    }
}

extension RunningProcess {
    static func fake(
        _ pid: pid_t, startTime: UInt64 = 1, parent: pid_t = 1, user: uid_t = getuid(), realUser: uid_t = getuid(),
        name: String = "node", path: String? = "/opt/node"
    ) -> RunningProcess {
        RunningProcess(pid: pid, startTime: startTime, parent: parent, user: user, realUser: realUser, name: name, path: path, folder: "/tmp")
    }
}

/// Time that passes only when a test says so, plus a little on every look so that no two moments are the same.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time = ContinuousClock.now
    func now() -> ContinuousClock.Instant { lock.withLock { time += .microseconds(1); return time } }
    func advance(by duration: Duration) { lock.withLock { time += duration } }
}

/// Made-up processes, and a record of the signals sent to them. No real process is touched.
final class World: @unchecked Sendable {
    struct Signal: Equatable { let pid: pid_t, number: Int32 }

    private let lock = NSLock()
    private var _listeners: [UInt16: Set<pid_t>]? = [:]
    private var _processes: [pid_t: RunningProcess] = [:]
    private var _signals: [Signal] = []
    private var _sendResult: Int32 = 0

    var listeners: [UInt16: Set<pid_t>]? {
        get { lock.withLock { _listeners } }
        set { lock.withLock { _listeners = newValue } }
    }
    var signals: [Signal] { lock.withLock { _signals } }
    var sendResult: Int32 {
        get { lock.withLock { _sendResult } }
        set { lock.withLock { _sendResult = newValue } }
    }

    func run(_ process: RunningProcess, on port: UInt16?) {
        lock.withLock {
            _processes[process.pid] = process
            if let port { _listeners?[port, default: []].insert(process.pid) }
        }
    }

    func end(_ pid: pid_t) {
        lock.withLock {
            _processes[pid] = nil
            _listeners = _listeners?.mapValues { $0.subtracting([pid]) }
        }
    }

    var table: ProcessTable {
        ProcessTable(listeners: { self.listeners }, process: { pid in self.lock.withLock { self._processes[pid] } })
    }

    var stopper: ProcessStopper {
        ProcessStopper(table: table) { pid, number in
            self.lock.withLock {
                self._signals.append(Signal(pid: pid, number: number))
                return self._sendResult
            }
        }
    }
}
