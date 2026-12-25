import Darwin

/// The only place that sends signals to other processes.
struct ProcessStopper: Sendable {
    enum Signal: Sendable {
        case terminate, kill
        var number: Int32 { self == .terminate ? SIGTERM : SIGKILL }
    }

    enum Result: Equatable {
        /// `others` are the pids that also listened on the port when the signal was sent.
        case sent(others: Set<pid_t>)
        /// It is no longer what the user confirmed, so nothing was sent.
        case changed
        case refused(String)
        case failed(errno: Int32)
    }

    var table = ProcessTable.live
    /// Returns 0 or the error number.
    var send: @Sendable (pid_t, Int32) -> Int32 = Self.sendSignal

    /// Checks everything again on fresh data right before the signal. That takes a few milliseconds, once per click.
    /// A process can still exit and its pid be reused in the microseconds in between. macOS has no way to rule that out.
    func stop(_ confirmed: RunningProcess, port: UInt16, with signal: Signal) -> Result {
        let pid = confirmed.pid
        guard pid > 1, pid != getpid(), !table.ancestors(of: getpid()).contains(pid) else {
            return .refused("Port Pulse depends on it.")
        }
        guard let listeners = table.listeners()?[port], listeners.contains(pid) else { return .changed }
        // Read after the listeners, so that both describe the same process.
        guard let current = table.process(pid), current.isSame(as: confirmed) else { return .changed }
        guard current.user == getuid(), current.realUser == getuid() else {
            return .refused("It belongs to another user.")
        }
        if let reason = StopRule.reason(against: current, port: port) { return .refused(reason) }

        switch send(pid, signal.number) {
        case 0: return .sent(others: listeners.subtracting([pid]))
        case ESRCH: return .changed
        case let error: return .failed(errno: error)
        }
    }

    private static let sendSignal: @Sendable (pid_t, Int32) -> Int32 = { pid, signal in
        #if DEBUG
        ScenarioDriver.logSignal(signal, to: pid)
        #endif
        return Darwin.kill(pid, signal) == 0 ? 0 : errno
    }
}
