import Foundation

/// Where the app looks up processes. Tests pass their own.
struct ProcessTable: Sendable {
    /// The pids listening on each port, or nil if they could not be read.
    var listeners: @Sendable () -> [UInt16: Set<pid_t>]?
    var process: @Sendable (pid_t) -> RunningProcess?

    static let live: ProcessTable = {
        let table = ProcessTable(listeners: { ListenerScanner.listeners() }, process: { RunningProcess.read($0) })
        #if DEBUG
        return ScenarioDriver.isRunning ? table.limited(toDescendantsOf: ScenarioDriver.demoRoot) : table
        #else
        return table
        #endif
    }()

    /// The process's parent, that one's parent and so on. Stops at the first one that cannot be read.
    func ancestors(of pid: pid_t) -> [pid_t] {
        var ancestors: [pid_t] = []
        var next = process(pid)?.parent
        while let pid = next, pid > 1, ancestors.count < 32 {
            ancestors.append(pid)
            next = process(pid)?.parent
        }
        return ancestors
    }

    /// Reads each process at most once. Meant for a single scan, since the answers do not change.
    func cached() -> ProcessTable {
        let cache = Cache()
        return ProcessTable(listeners: listeners, process: { [process] in cache.value(for: $0, or: process) })
    }

    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var processes: [pid_t: RunningProcess?] = [:]

        func value(for pid: pid_t, or read: (pid_t) -> RunningProcess?) -> RunningProcess? {
            lock.withLock {
                if let known = processes[pid] { return known }
                let process = read(pid)
                processes[pid] = .some(process)
                return process
            }
        }
    }

    #if DEBUG
    /// Recordings must never show or stop a process that is not part of the demo. Without a root, nothing is visible.
    func limited(toDescendantsOf root: pid_t?) -> ProcessTable {
        ProcessTable(
            listeners: { [self] in
                listeners()?.compactMapValues { pids in
                    let demo = pids.filter { pid in root.map { ancestors(of: pid).contains($0) } ?? false }
                    return demo.isEmpty ? nil : demo
                }
            },
            process: process
        )
    }
    #endif
}
