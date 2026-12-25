import Darwin

/// Finds the TCP ports this user's processes listen on, by asking the kernel.
///
/// Nothing connects to the ports, so the servers never notice. IPv4 and IPv6 listeners are both found.
/// Processes of other users, root included, are not visible.
enum ListenerScanner {
    /// Returns nil if the process list could not be read.
    static func listeningPorts() -> Set<UInt16>? {
        guard let pids = ownProcesses() else { return nil }
        return pids.reduce(into: []) { ports, pid in ports.formUnion(listeningPorts(of: pid)) }
    }

    private static func ownProcesses() -> [pid_t]? {
        let size = MemoryLayout<pid_t>.stride
        let needed = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), nil, 0)
        guard needed > 0 else { return nil }
        // Leave room for processes that start between the two calls.
        var pids = [pid_t](repeating: 0, count: Int(needed) / size + 64)
        let used = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), &pids, Int32(pids.count * size))
        guard used > 0 else { return nil }
        return pids.prefix(Int(used) / size).filter { $0 > 0 }
    }

    private static func listeningPorts(of pid: pid_t) -> Set<UInt16> {
        let size = MemoryLayout<proc_fdinfo>.stride
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return [] } // it has exited, or may not be inspected
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(needed) / size + 16)
        let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &descriptors, Int32(descriptors.count * size))
        guard used > 0 else { return [] }

        var ports: Set<UInt16> = []
        for descriptor in descriptors.prefix(Int(used) / size) where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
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
}
