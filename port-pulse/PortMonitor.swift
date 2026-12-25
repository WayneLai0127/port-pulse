import Combine
import Foundation

/// Checks every few seconds whether something listens on the chosen port.
@MainActor
final class PortMonitor: ObservableObject {
    /// Nil until the first check has finished.
    @Published private(set) var status: PortStatus?
    @Published private(set) var holders: [PortHolder] = []
    /// The other ports in use, as of the last check with `listsAllPorts`.
    @Published private(set) var listings: [PortListing] = []
    /// When that check finished, or nil before the first one. Uptimes are shown as of then, so they are right as soon as the menu opens.
    @Published private(set) var listedAt: Date?
    /// Reading names and folders for every port takes longer, so it is only done while the menu is open.
    var listsAllPorts = false { didSet { if listsAllPorts, !oldValue { check() } } }
    /// Called with the result of every check, changed or not.
    var onScan: ((PortScan) -> Void)?

    private let settings: AppSettings
    private let table: ProcessTable
    /// The time, which tests replace.
    let now: @Sendable () -> ContinuousClock.Instant
    private var timer: Timer?
    private var subscriptions: Set<AnyCancellable> = []
    private(set) var isChecking = false
    private var needsAnotherCheck = false

    init(settings: AppSettings, table: ProcessTable = .live, now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }) {
        self.settings = settings
        self.table = table
        self.now = now
    }

    var isMonitoring: Bool { timer != nil }

    func start() {
        stop()
        // Both publish their current value at once, which starts the timer and the first check.
        settings.$interval.removeDuplicates().sink { [weak self] in self?.schedule(every: $0) }.store(in: &subscriptions)
        settings.$port.removeDuplicates().sink { [weak self] _ in self?.check() }.store(in: &subscriptions)
    }

    func stop() {
        subscriptions = []
        timer?.invalidate()
        timer = nil
    }

    /// While a check is running this asks for one more after it, so the caller always gets one that starts later.
    func check() {
        guard !isChecking else { return needsAnotherCheck = true }
        isChecking = true
        Task {
            let port = settings.port, listsAllPorts = listsAllPorts
            let scan = await Task.detached(priority: .utility) { [table, now] in
                PortScan(port: port, table: table, startedAt: now(), listsAllPorts: listsAllPorts)
            }.value
            isChecking = false
            let isOutdated = port != settings.port
            if !isOutdated { publish(scan) }
            if isOutdated || needsAnotherCheck {
                needsAnotherCheck = false
                check()
            }
        }
    }

    private func publish(_ scan: PortScan) {
        if scan.status != status { status = scan.status }
        if scan.holders != holders { holders = scan.holders }
        if let listings = scan.listings {
            if listings != self.listings { self.listings = listings }
            listedAt = Date()
        }
        onScan?(scan)
    }

    private func schedule(every seconds: Int) {
        timer?.invalidate()
        let interval = TimeInterval(seconds)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        // Lets macOS group this wake-up with others, which saves power.
        timer.tolerance = interval * 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
