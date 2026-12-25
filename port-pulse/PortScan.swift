import Darwin

/// A process that keeps the port in use, with the workers that share its socket folded in.
struct PortHolder: Equatable, Identifiable, Sendable {
    let process: RunningProcess
    let workers: Int

    var id: String { "\(process.pid)-\(process.startTime)" }
}

/// What one check of a port found.
struct PortScan: Sendable {
    let port: UInt16
    let startedAt: ContinuousClock.Instant
    /// Nil if the listeners could not be read.
    let pids: Set<pid_t>?
    let holders: [PortHolder]
    /// The other ports, sorted. Nil unless they were asked for.
    let listings: [PortListing]?

    var status: PortStatus { pids.map { $0.isEmpty ? .idle : .running } ?? .unknown }

    init(port: UInt16, table: ProcessTable, startedAt: ContinuousClock.Instant, listsAllPorts: Bool = false) {
        let table = table.cached()
        let listeners = table.listeners()
        self.port = port
        self.startedAt = startedAt
        pids = listeners.map { $0[port] ?? [] }
        holders = Self.holders(of: pids ?? [], in: table)
        listings = !listsAllPorts ? nil : listeners?.filter { $0.key != port }.sorted { $0.key < $1.key }.compactMap { port, pids in
            let holders = Self.holders(of: pids, in: table)
            return holders.isEmpty ? nil : PortListing(port: port, holders: holders)
        }
    }

    /// Servers such as nginx and gunicorn share one socket with their workers. The topmost process is the one to stop.
    private static func holders(of pids: Set<pid_t>, in table: ProcessTable) -> [PortHolder] {
        let topmost = Dictionary(grouping: pids) { pid in table.ancestors(of: pid).last(where: pids.contains) ?? pid }
        return topmost.sorted { $0.key < $1.key }.compactMap { pid, members in
            table.process(pid).map { PortHolder(process: $0, workers: members.count - 1) }
        }
    }
}
