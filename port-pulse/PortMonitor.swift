import Foundation

enum PortStatus: String {
    case unknown = "UNKNOWN"
    case idle = "IDLE"
    case running = "RUNNING"
}

/// Checks every few seconds whether something listens on one port.
@MainActor
final class PortMonitor: ObservableObject {
    static let intervalRange: ClosedRange<TimeInterval> = 1...3600

    @Published private(set) var port: UInt16 = 3000
    @Published private(set) var interval: TimeInterval = 5
    @Published private(set) var status = PortStatus.unknown

    private let scan: @Sendable () -> Set<UInt16>?
    private var timer: Timer?
    private(set) var isChecking = false

    init(scan: @escaping @Sendable () -> Set<UInt16>? = { ListenerScanner.listeningPorts() }) {
        self.scan = scan
    }

    var isMonitoring: Bool { timer != nil }

    func start() {
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        // Lets macOS group this wake-up with others, which saves power.
        timer.tolerance = interval * 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        check()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Returns false, and changes nothing, unless the text is a port from 1 to 65535.
    @discardableResult
    func setPort(_ text: String) -> Bool {
        guard let port = UInt16(text.trimmingCharacters(in: .whitespaces)), port > 0 else { return false }
        if port != self.port {
            self.port = port
            check()
        }
        return true
    }

    /// Returns false, and changes nothing, unless the text is a number of seconds in `intervalRange`.
    @discardableResult
    func setInterval(_ text: String) -> Bool {
        guard let interval = TimeInterval(text.trimmingCharacters(in: .whitespaces)),
              Self.intervalRange.contains(interval) else { return false }
        if interval != self.interval {
            self.interval = interval
            if isMonitoring { start() }
        }
        return true
    }

    func check() {
        guard !isChecking else { return }
        isChecking = true
        Task {
            let ports = await Task.detached(priority: .utility) { [scan] in scan() }.value
            isChecking = false
            // Uses the port as it is now, which may have changed during the scan.
            let status: PortStatus = ports.map { $0.contains(port) ? .running : .idle } ?? .unknown
            if status != self.status { self.status = status }
        }
    }
}
