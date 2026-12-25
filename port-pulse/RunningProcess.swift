import Foundation

/// What the kernel says about a process at one moment.
struct RunningProcess: Equatable, Sendable {
    let pid: pid_t
    /// Microseconds since 1970. With the pid, this tells a process from a later one that got the same pid.
    let startTime: UInt64
    let parent: pid_t
    let user: uid_t
    let realUser: uid_t
    let name: String
    /// Nil if the program file has been deleted since the process started.
    let path: String?
    let folder: String?

    /// The folder as it is written in a terminal, or nil if it says nothing.
    var shownFolder: String? {
        folder.flatMap { $0.isEmpty || $0 == "/" ? nil : ($0 as NSString).abbreviatingWithTildeInPath }
    }

    /// Whether this is still the process that was shown. `exec` keeps the pid and start time, so the program counts too.
    func isSame(as other: RunningProcess) -> Bool {
        pid == other.pid && startTime == other.startTime && name == other.name && path == other.path
    }

    /// Returns nil if the process is gone or belongs to another user.
    static func read(_ pid: pid_t) -> RunningProcess? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }

        // `pbi_comm` is cut to 15 characters, `pbi_name` to 31.
        let name = string(from: info.pbi_name), shortName = string(from: info.pbi_comm)
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let hasPath = proc_pidpath(pid, &path, UInt32(path.count)) > 0

        var folders = proc_vnodepathinfo()
        let foldersSize = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        let hasFolder = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &folders, foldersSize) == foldersSize

        return RunningProcess(
            pid: pid,
            startTime: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec,
            parent: pid_t(bitPattern: info.pbi_ppid),
            user: info.pbi_uid,
            realUser: info.pbi_ruid,
            name: name.isEmpty ? shortName : name,
            path: hasPath ? String(cString: path) : nil,
            folder: hasFolder ? string(from: folders.pvi_cdir.vip_path) : nil
        )
    }

    /// Reads a C string that Swift imports as a tuple.
    private static func string<Tuple>(from tuple: Tuple) -> String {
        withUnsafeBytes(of: tuple) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
