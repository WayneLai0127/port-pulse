import Combine
import Foundation

/// Asks before stopping a process, then watches the port to report what really happened.
@MainActor
final class StopController: ObservableObject {
    struct Confirmation: Equatable {
        let process: RunningProcess
        let port: UInt16
        let signal: ProcessStopper.Signal
        /// The rows shown when the question was asked.
        let holders: [PortHolder.ID]
    }

    /// Force Quit is offered only after the process had this long to finish its work.
    static let patience = Duration.seconds(10)
    /// How long a new process on the port still counts as a result of the stop.
    static let watch = Duration.seconds(15)
    /// Between checks while the outcome is open.
    static let recheck = Duration.seconds(2)
    /// A process that is still there after this long is no longer expected to stop.
    static let limit = Duration.seconds(300)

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
    private var attempt: Attempt?
    private var followUp: Task<Void, Never>?
    private var subscription: AnyCancellable?

    init(settings: AppSettings, monitor: PortMonitor, stopper: ProcessStopper) {
        self.settings = settings
        self.monitor = monitor
        self.stopper = stopper
        monitor.onScan = { [weak self] in self?.update(with: $0) }
        subscription = settings.$port.removeDuplicates().dropFirst().sink { [weak self] _ in self?.reset() }
    }

    func ask(toStop process: RunningProcess, with signal: ProcessStopper.Signal) {
        confirmation = Confirmation(process: process, port: settings.port, signal: signal, holders: monitor.holders.map(\.id))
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
        let process = confirmation.process, port = confirmation.port
        switch stopper.stop(process, port: port, with: confirmation.signal) {
        case .sent(let others):
            attempt = Attempt(process: process, port: port, sentAt: monitor.now(), others: others)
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
        guard scan.port == settings.port else { return }
        // New rows would move the buttons under the pointer, so any change closes the question.
        let isStillThere = confirmation.map { confirmation in
            scan.holders.contains { $0.process.isSame(as: confirmation.process) }
        } ?? false
        if let confirmation, !isStillThere || confirmation.holders != scan.holders.map(\.id) {
            let process = confirmation.process
            self.confirmation = nil
            if scan.pids == nil {
                message = nil
            } else if isStillThere {
                message = "What uses port \(scan.port) has changed, so nothing was stopped."
            } else {
                message = "\(process.name) (pid \(process.pid)) no longer uses port \(scan.port)."
            }
        }
        guard let pids = scan.pids else { return }
        // An older scan may still show the process as it was before the signal.
        guard let attempt, scan.startedAt > attempt.sentAt else { return }
        let elapsed = attempt.sentAt.duration(to: monitor.now())
        let process = attempt.process
        let isAlive = stopper.table.process(process.pid)?.isSame(as: process) ?? false

        if isAlive, pids.contains(process.pid) {
            if elapsed >= Self.limit {
                reset()
            } else if elapsed >= Self.recheck {
                message = "\(process.name) has not stopped yet."
                canForceQuit = elapsed >= Self.patience
            }
            return
        }
        stopping = nil
        canForceQuit = false
        if let new = scan.holders.map(\.process).first(where: { !attempt.others.contains($0.pid) && !$0.isSame(as: process) }) {
            message = new.path == process.path
                ? "\(new.name) started again (pid \(new.pid))."
                : "Port \(scan.port) is now used by \(new.name) (pid \(new.pid))."
            finish()
            return
        }
        let result = isAlive ? "\(process.name) no longer uses port \(scan.port)." : "Stopped \(process.name)."
        // The process may have exited after the scan saw it.
        let others = pids.subtracting([process.pid]).count
        switch others {
        case 0: message = result
        case 1: message = "\(result) 1 other process still uses the port."
        default: message = "\(result) \(others) other processes still use the port."
        }
        if elapsed >= Self.watch { finish() }
    }

    /// Checks more often than the chosen interval while the outcome is open.
    private func keepChecking() {
        followUp?.cancel()
        followUp = Task { [weak self] in
            // One check more than the watch needs, so that the last one ends it.
            for _ in 0...Int(Self.watch / Self.recheck) {
                try? await Task.sleep(for: Self.recheck)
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
