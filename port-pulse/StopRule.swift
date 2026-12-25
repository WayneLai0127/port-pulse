import Foundation

/// Processes that must not be stopped from here, because that would break more than the port or not free it.
enum StopRule {
    private static let containerPaths = ["/Docker.app/", "/OrbStack.app/"]
    private static let containerNames = ["com.docker.", "OrbStack", "limactl", "colima", "qemu-system-", "gvproxy", "podman", "vpnkit"]
    private static let sshNames: Set = ["ssh", "sshd", "sshd-session", "autossh"]
    private static let systemPaths = ["/System/", "/usr/libexec/", "/usr/sbin/"]

    /// Says why the process cannot be stopped, or returns nil if it can.
    static func reason(against process: RunningProcess, port: UInt16) -> String? {
        if isContainer(process) { return "Published by a container. Stop the container instead." }
        guard let path = process.path else {
            return "Its program file was deleted. Stop it where it was started."
        }
        if !sshNames.isDisjoint(with: names(of: process)) {
            return "Forwarded over SSH. Close that connection instead."
        }
        if path.hasPrefix("/System/Library/CoreServices/"), [5000, 7000].contains(port) {
            return "AirPlay Receiver. Turn it off in System Settings."
        }
        if isPartOfMacOS(path) {
            return "Part of macOS."
        }
        return nil
    }

    static func isContainer(_ process: RunningProcess) -> Bool {
        containerPaths.contains { process.path?.contains($0) ?? false }
            || names(of: process).contains { name in containerNames.contains(where: name.hasPrefix) }
    }

    static func isPartOfMacOS(_ path: String) -> Bool {
        systemPaths.contains(where: path.hasPrefix)
    }

    private static func names(of process: RunningProcess) -> [String] {
        [process.name] + (process.path.map { [URL(fileURLWithPath: $0).lastPathComponent] } ?? [])
    }
}
