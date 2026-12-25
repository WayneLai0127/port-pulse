import Darwin

/// Finds which of this user's processes listen on which TCP ports, by asking the kernel.
///
/// Nothing connects to the ports, so the servers never notice. IPv4 and IPv6 listeners are both found.
/// Processes of other users, root included, are not visible.
enum ListenerScanner {
    /// Returns nil if the process list could not be read.
    static func listeners() -> [UInt16: Set<pid_t>]? {
        guard let pids = ownProcesses() else { return nil }
        return pids.reduce(into: [:]) { listeners, pid in
            for port in listeningPorts(of: pid) { listeners[port, default: []].insert(pid) }
        }
    }

    private static func ownProcesses() -> [pid_t]? {
        readList(of: pid_t()) { proc_listpids(UInt32(PROC_UID_ONLY), getuid(), $0, $1) }?.filter { $0 > 0 }
    }

    private static func listeningPorts(of pid: pid_t) -> Set<UInt16> {
        // Nil here means the process has exited or may not be inspected.
        let descriptors = readList(of: proc_fdinfo()) { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0, $1) } ?? []

        var ports: Set<UInt16> = []
        for descriptor in descriptors where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let infoSize = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, &info, infoSize) == infoSize,
                  info.psi.soi_kind == Int32(SOCKINFO_TCP),
                  info.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
            let networkOrder = UInt16(truncatingIfNeeded: info.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport)
            ports.insert(UInt16(bigEndian: networkOrder))
        }
        return ports
    }

    /// Reads a list whose length can change between asking for its size and reading it.
    /// A full buffer may have cut the list short, so that is read again with more room.
    private static func readList<Element>(
        of empty: Element, _ read: (UnsafeMutableRawPointer?, Int32) -> Int32
    ) -> [Element]? {
        let stride = MemoryLayout<Element>.stride
        var count = Int(read(nil, 0)) / stride
        guard count > 0 else { return nil }
        while true {
            count += 32
            var list = [Element](repeating: empty, count: count)
            let used = list.withUnsafeMutableBytes { Int(read($0.baseAddress, Int32($0.count))) }
            guard used > 0 else { return nil }
            if used < count * stride { return Array(list.prefix(used / stride)) }
            count *= 2
        }
    }
}
