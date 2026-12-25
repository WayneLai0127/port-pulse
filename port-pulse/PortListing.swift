import Foundation

/// A port other than the watched one, and who listens on it.
struct PortListing: Equatable, Identifiable, Sendable {
    let port: UInt16
    /// Never empty.
    let holders: [PortHolder]

    var id: UInt16 { port }
    var process: RunningProcess { holders[0].process }
    /// Several unrelated processes can share a port. The oldest one says how long it has been in use.
    var startTime: UInt64 { holders.map(\.process.startTime).min() ?? process.startTime }
}

/// The rows of the list, in the order they are shown.
struct PortSections: Equatable {
    /// A port with nothing listening on it has no listing.
    struct Row: Equatable, Identifiable {
        let port: UInt16
        let listing: PortListing?
        var id: UInt16 { port }
    }

    var pinned: [Row] = []
    var main: [Row] = []
    var background: [Row] = []
    var hidden: [Row] = []

    static let empty = PortSections(listings: [], watched: 0, pinned: [], hidden: [], recent: [])

    /// `recent` are ports that were watched since the menu opened. They stay in the list, even when idle.
    init(listings: [PortListing], watched: UInt16, pinned: Set<UInt16>, hidden: Set<UInt16>, recent: Set<UInt16>) {
        let byPort = Dictionary(uniqueKeysWithValues: listings.map { ($0.port, $0) })
        for port in Set(byPort.keys).union(pinned).union(recent).subtracting([watched]).sorted() {
            let row = Row(port: port, listing: byPort[port])
            if pinned.contains(port) {
                self.pinned.append(row)
            } else if hidden.contains(port) {
                if row.listing != nil { self.hidden.append(row) }
            } else if let process = row.listing?.process, BackgroundRule.matches(process) {
                background.append(row)
            } else {
                main.append(row)
            }
        }
    }
}

/// Programs that are part of macOS or an installed app, which a developer rarely looks for.
enum BackgroundRule {
    static func matches(_ process: RunningProcess) -> Bool {
        guard let path = process.path, !StopRule.isContainer(process) else { return false }
        if StopRule.isPartOfMacOS(path) { return true }
        // An app that is still being developed runs from elsewhere, and Xcode brings its own python3 and git.
        return appFolders.contains(where: path.hasPrefix) && path.contains(".app/Contents/") && !path.contains(".app/Contents/Developer/")
    }

    private static let appFolders: [String] = {
        var folders = ["/Applications/", NSHomeDirectory() + "/Applications/"]
        #if DEBUG
        if ScenarioDriver.isRunning { folders.append("/private/tmp/port-pulse-demo/Applications/") }
        #endif
        return folders
    }()
}

/// How long a process has been running, by the clock on the wall, so time asleep counts too.
enum Uptime {
    /// From here on a server was probably forgotten.
    static let limit: TimeInterval = {
        #if DEBUG
        if let seconds = ScenarioDriver.staleSeconds { return seconds }
        #endif
        return 8 * 3600
    }()

    static func seconds(since startTime: UInt64, now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince1970 - Double(startTime) / 1_000_000)
    }

    static func text(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<60: "up <1 min"
        case ..<3600: "up \(Int(seconds / 60)) min"
        case ..<86400: "up \(Int(seconds / 3600)) h"
        default: "up \(Int(seconds / 86400)) d"
        }
    }

    /// Pinned ports and installed apps are meant to stay up, and there is no point in pointing at what cannot be stopped here.
    static func isStale(_ seconds: TimeInterval, process: RunningProcess, port: UInt16, isPinned: Bool, limit: TimeInterval = limit) -> Bool {
        seconds >= limit && !isPinned && !BackgroundRule.matches(process) && StopRule.reason(against: process, port: port) == nil
    }
}
