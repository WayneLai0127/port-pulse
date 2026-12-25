import Combine
import Foundation

/// Asks before stopping a process, then watches the port to report what really happened.
@MainActor
final class StopController: ObservableObject {
    struct Confirmation: Equatable {
        let process: RunningProcess
        let signal: ProcessStopper.Signal
    }

    /// Force Quit is offered only after the process had this long to finish its work.
    static let patience = Duration.seconds(10)
    /// How long a new process on the port still counts as a result of the stop.
    static let watch = Duration.seconds(15)

    @Published private(set) var confirmation: Confirmation?
    @Published private(set) var message: String?
    /// The process that got a signal and still listens.
    @Published private(set) var stopping: RunningProcess?
    @Published private(set) var canForceQuit = false

    private struct Attempt {
        let process: RunningProcess
        let port: UInt16
        let sentAt: ContinuousClock.Instant
        let others: Set<pid_t>
    }

    private let monitor: PortMonitor
    private let settings: AppSettings
    private let stopper: ProcessStopper
    private let now: () -> ContinuousClock.Instant
    private var attempt: Attempt?
    private var followUp: Task<Void, Never>?
    private var subscription: AnyCancellable?

    init(
        settings: AppSettings, monitor: PortMonitor, stopper: ProcessStopper = ProcessStopper(),
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        self.settings = settings
        self.monitor = monitor
        self.stopper = stopper
        self.now = now
        monitor.onScan = { [weak self] in self?.update(with: $0) }
        subscription = settings.$port.removeDuplicates().dropFirst().sink { [weak self] _ in self?.reset() }
    }

    func ask(toStop process: RunningProcess, with signal: ProcessStopper.Signal) {
        confirmation = Confirmation(process: process, signal: signal)
        message = nil
    }

    func cancel() {
        confirmation = nil
    }

    func menuDidClose() {
        cancel()
        if attempt == nil { message = nil }
    }

    func confirm() {
        guard let confirmation else { return }
        self.confirmation = nil
        let process = confirmation.process, port = settings.port
        switch stopper.stop(process, port: port, with: confirmation.signal) {
        case .sent(let others):
            attempt = Attempt(process: process, port: port, sentAt: now(), others: others)
            stopping = process
            canForceQuit = false
            message = "Stopping \(process.name)…"
            keepChecking()
        case .changed:
            message = "It changed, so nothing was stopped."
            monitor.check()
        case .refused(let reason):
            message = "Not stopped. \(reason)"
        case .failed(let error):
            message = "Not stopped: \(String(cString: strerror(error)))."
        }
    }

    private func update(with scan: PortScan) {
        guard scan.port == settings.port, let pids = scan.pids else { return }
        if let process = confirmation?.process, !scan.holders.contains(where: { $0.process.isSame(as: process) }) {
            confirmation = nil
            message = "\(process.name) (pid \(process.pid)) no longer uses port \(scan.port)."
        }
        // An older scan may still show the process as it was before the signal.
        guard let attempt, scan.startedAt > attempt.sentAt else { return }
        let elapsed = attempt.sentAt.duration(to: now())
        let process = attempt.process
        let isAlive = stopper.table.process(process.pid)?.isSame(as: process) ?? false

        if isAlive, pids.contains(process.pid) {
            message = "\(process.name) has not stopped yet."
            canForceQuit = elapsed >= Self.patience
            return
        }
        stopping = nil
        canForceQuit = false
        let known = attempt.others.union([process.pid])
        if let new = scan.holders.first(where: { !known.contains($0.process.pid) })?.process {
            message = new.path == process.path
                ? "\(new.name) started again (pid \(new.pid))."
                : "Port \(scan.port) is now used by \(new.name) (pid \(new.pid))."
            finish()
            return
        }
        let result = isAlive ? "\(process.name) no longer uses port \(scan.port)." : "Stopped \(process.name)."
        switch pids.count {
        case 0: message = result
        case 1: message = "\(result) 1 other process still uses the port."
        default: message = "\(result) \(pids.count) other processes still use the port."
        }
        if elapsed >= Self.watch { finish() }
    }

    /// Checks more often than the chosen interval while the outcome is open.
    private func keepChecking() {
        followUp?.cancel()
        followUp = Task { [weak self] in
            for _ in 0..<8 {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self, self.attempt != nil else { return }
                self.monitor.check()
            }
        }
    }

    private func finish() {
        attempt = nil
        followUp?.cancel()
    }

    private func reset() {
        finish()
        confirmation = nil
        stopping = nil
        canForceQuit = false
        message = nil
    }
}
