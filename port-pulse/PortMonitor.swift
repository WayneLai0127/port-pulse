import Combine
import Foundation

/// Checks every few seconds whether something listens on the chosen port.
@MainActor
final class PortMonitor: ObservableObject {
    /// Nil until the first check has finished.
    @Published private(set) var status: PortStatus?

    private let settings: AppSettings
    private let scan: @Sendable () -> Set<UInt16>?
    private var timer: Timer?
    private var subscriptions: Set<AnyCancellable> = []
    private(set) var isChecking = false

    init(settings: AppSettings, scan: @escaping @Sendable () -> Set<UInt16>? = { ListenerScanner.listeningPorts() }) {
        self.settings = settings
        self.scan = scan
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

    func check() {
        guard !isChecking else { return }
        isChecking = true
        Task {
            let ports = await Task.detached(priority: .utility) { [scan] in scan() }.value
            isChecking = false
            // Uses the port as it is now, which may have changed during the scan.
            let status: PortStatus = ports.map { $0.contains(settings.port) ? .running : .idle } ?? .unknown
            if status != self.status { self.status = status }
        }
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
