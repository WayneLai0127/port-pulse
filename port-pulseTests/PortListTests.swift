import XCTest
@testable import port_pulse

final class PortSectionsTests: XCTestCase {
    private func listing(_ port: UInt16, _ process: RunningProcess = .fake(500)) -> PortListing {
        PortListing(port: port, holders: [PortHolder(process: process, workers: 0)])
    }

    private func ports(_ rows: [PortSections.Row]) -> [UInt16] { rows.map(\.port) }

    func testSortsEachPortIntoOneGroup() {
        let app = RunningProcess.fake(600, name: "Player", path: "/Applications/Player.app/Contents/MacOS/Player")
        let sections = PortSections(
            listings: [listing(3000), listing(8000), listing(5173), listing(9000), listing(7000, app), listing(7001, app)],
            watched: 3000, pinned: [7001, 4000], hidden: [9000, 9999], recent: [8000, 6000]
        )
        XCTAssertEqual(ports(sections.pinned), [4000, 7001])
        XCTAssertNil(sections.pinned[0].listing, "a pinned port stays while nothing listens")
        XCTAssertEqual(ports(sections.main), [5173, 6000, 8000], "a port that was just watched stays too")
        XCTAssertEqual(ports(sections.background), [7000])
        XCTAssertEqual(ports(sections.hidden), [9000], "only hidden ports that are in use are counted")
    }

    func testTheWatchedPortIsNeverInTheList() {
        let sections = PortSections(listings: [listing(3000)], watched: 3000, pinned: [3000], hidden: [], recent: [3000])
        XCTAssertEqual(sections, .empty)
    }

    func testBackgroundRule() {
        let background = [
            "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", "/usr/libexec/rapportd",
            "/Applications/Player.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper",
            NSHomeDirectory() + "/Applications/Player.app/Contents/MacOS/Player",
        ]
        let foreground = [
            "/opt/homebrew/bin/node", "/usr/bin/ruby", "/Applications/Docker.app/Contents/MacOS/com.docker.backend",
            "/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python",
            NSHomeDirectory() + "/my-app/node_modules/electron/dist/Electron.app/Contents/MacOS/Electron", nil,
        ]
        for path in background { XCTAssertTrue(BackgroundRule.matches(.fake(1, path: path)), path) }
        for path in foreground { XCTAssertFalse(BackgroundRule.matches(.fake(1, path: path)), path ?? "deleted") }
    }
}

final class PortListingScanTests: XCTestCase {
    // Several servers often share a parent, and reading a process is what makes this scan slower than the others.
    func testReadsEachProcessOnceForAllPorts() {
        let world = World(), reads = Reads()
        world.run(.fake(10, parent: 1), on: nil)
        for port in 0..<4 { world.run(.fake(pid_t(500 + port), parent: 10), on: UInt16(3000 + port)) }
        var table = world.table
        table.process = { [process = table.process] in reads.add($0); return process($0) }

        let scan = PortScan(port: 3000, table: table, startedAt: .now, listsAllPorts: true)
        XCTAssertEqual(scan.listings?.map(\.port), [3001, 3002, 3003])
        XCTAssertEqual(reads.counts, [10: 1, 500: 1, 501: 1, 502: 1, 503: 1])
    }

    private final class Reads: @unchecked Sendable {
        private let lock = NSLock()
        private var _counts: [pid_t: Int] = [:]
        var counts: [pid_t: Int] { lock.withLock { _counts } }
        func add(_ pid: pid_t) { lock.withLock { _counts[pid, default: 0] += 1 } }
    }
}

final class UptimeTests: XCTestCase {
    func testText() {
        let texts: [(TimeInterval, String)] = [
            (0, "up <1 min"), (59, "up <1 min"), (60, "up 1 min"), (3599, "up 59 min"),
            (3600, "up 1 h"), (86399, "up 23 h"), (86400, "up 1 d"), (200_000, "up 2 d"),
        ]
        for (seconds, text) in texts { XCTAssertEqual(Uptime.text(seconds), text) }
    }

    func testAStartInTheFutureCountsAsNow() {
        XCTAssertEqual(Uptime.seconds(since: 2_000_000, now: Date(timeIntervalSince1970: 1)), 0)
        XCTAssertEqual(Uptime.seconds(since: 2_000_000, now: Date(timeIntervalSince1970: 5)), 3)
    }

    func testAnOldServerIsStaleUnlessItIsMeantToRun() {
        XCTAssertEqual(Uptime.limit, 8 * 3600)
        let docker = RunningProcess.fake(1, name: "com.docker.backend")
        let hours: TimeInterval = 8 * 3600
        XCTAssertTrue(Uptime.isStale(hours, process: .fake(1), port: 3000, isPinned: false))
        XCTAssertFalse(Uptime.isStale(hours - 1, process: .fake(1), port: 3000, isPinned: false))
        XCTAssertFalse(Uptime.isStale(hours, process: .fake(1), port: 3000, isPinned: true))
        XCTAssertFalse(Uptime.isStale(hours, process: docker, port: 3000, isPinned: false))
        let app = RunningProcess.fake(1, name: "Player", path: "/Applications/Player.app/Contents/MacOS/Player")
        XCTAssertFalse(Uptime.isStale(hours, process: app, port: 3000, isPinned: false))
    }

    func testTheOldestHolderCounts() {
        let holders = [RunningProcess.fake(1, startTime: 9), .fake(2, startTime: 4)].map { PortHolder(process: $0, workers: 0) }
        XCTAssertEqual(PortListing(port: 3000, holders: holders).startTime, 4)
    }
}

@MainActor
final class PortListControllerTests: XCTestCase {
    private let world = World()
    private var settings: AppSettings!
    private var monitor: PortMonitor!
    private var portEntry: PortEntry!
    private var stop: StopController!
    private var list: PortListController!

    override func setUp() async throws {
        world.run(.fake(500), on: 3000)
        world.run(.fake(501), on: 8080)
        world.run(.fake(502), on: 5173)
        settings = AppSettings(defaults: temporaryDefaults())
        monitor = PortMonitor(settings: settings, table: world.table)
        portEntry = PortEntry(settings: settings)
        stop = StopController(settings: settings, monitor: monitor, stopper: world.stopper)
        list = PortListController(settings: settings, monitor: monitor, portEntry: portEntry, stop: stop)
    }

    override func tearDown() async throws { monitor.stop() }

    // Reading every process costs time, so a closed menu must not do it.
    func testReadsOtherPortsOnlyWhileTheMenuIsOpen() async {
        let scans = Scans(monitor)
        monitor.check()
        await waitUntil { scans.all.count == 1 && !self.monitor.isChecking }
        XCTAssertNil(scans.all[0].listings)
        XCTAssertNil(monitor.listedAt, "the menu must not claim that nothing else is listening yet")

        list.menuWillOpen()
        await waitUntil { self.monitor.listings.map(\.port) == [5173, 8080] }
        XCTAssertNotNil(monitor.listedAt)
        list.menuDidClose()
        await waitUntil { !self.monitor.isChecking }
        let count = scans.all.count
        monitor.check()
        await waitUntil { scans.all.count > count }
        XCTAssertNil(scans.all.last?.listings)
    }

    // The menu can stay closed for hours, and its uptimes must not be from the last time it was open.
    func testUptimesAreRenewedEachTimeTheMenuOpens() async {
        list.menuWillOpen()
        await waitUntil { !self.monitor.listings.isEmpty }
        list.menuDidClose()
        await waitUntil { !self.monitor.isChecking }
        let listings = monitor.listings, reopened = Date()
        list.menuWillOpen()
        await waitUntil { self.monitor.listedAt ?? .distantPast > reopened }
        XCTAssertEqual(monitor.listings, listings)
    }

    func testWatchingAPortWinsOverWhatWasTyped() {
        portEntry.text = "80"
        list.watch(8080)
        XCTAssertEqual(settings.port, 8080)
        XCTAssertEqual(portEntry.text, "8080")
        portEntry.finish()
        XCTAssertEqual(settings.port, 8080)
    }

    func testAPortStaysInTheListUntilTheMenuCloses() {
        settings.port = 4000
        XCTAssertEqual(list.recent, [], "the menu was closed")
        list.menuWillOpen()
        list.watch(8080)
        list.watch(5173)
        XCTAssertEqual(list.recent, [4000, 8080])
        list.menuDidClose()
        XCTAssertEqual(list.recent, [])
    }

    func testDoesNotLeaveAPortWhileItsProcessIsStopping() {
        stop.ask(toStop: .fake(500), with: .terminate)
        stop.confirm()
        XCTAssertNotNil(stop.stopping)
        list.watch(8080)
        XCTAssertEqual(settings.port, 3000)
    }

    func testPinnedAndHiddenPortsAreKeptAndExcludeEachOther() {
        let defaults = temporaryDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.setPinned(true, port: 8080)
        settings.setPinned(true, port: 3000)
        settings.setHidden(true, port: 8080)
        XCTAssertEqual(settings.pinnedPorts, [3000])
        XCTAssertEqual(settings.hiddenPorts, [8080])

        var relaunched = AppSettings(defaults: defaults)
        XCTAssertEqual(relaunched.pinnedPorts, [3000])
        XCTAssertEqual(relaunched.hiddenPorts, [8080])
        relaunched.setPinned(true, port: 8080)
        XCTAssertEqual(relaunched.hiddenPorts, [])

        defaults.set([0, 70000, "abc", 4000, "5000"] as [Any], forKey: "pinnedPorts")
        defaults.set([4000, 6000], forKey: "hiddenPorts")
        relaunched = AppSettings(defaults: defaults)
        XCTAssertEqual(relaunched.pinnedPorts, [4000, 5000])
        XCTAssertEqual(relaunched.hiddenPorts, [6000])
    }

    @MainActor
    private final class Scans {
        private(set) var all: [PortScan] = []
        init(_ monitor: PortMonitor) {
            let forward = monitor.onScan
            monitor.onScan = { [weak self] in forward?($0); self?.all.append($0) }
        }
    }
}
