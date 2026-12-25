import Foundation

/// What the user can choose, kept between launches.
@MainActor
final class AppSettings: ObservableObject {
    /// Seconds between checks.
    static let intervals = [1, 2, 5, 10, 30, 60]
    static let defaultPort: UInt16 = 3000
    static let defaultInterval = 5

    @Published var port: UInt16 { didSet { defaults.set(Int(port), forKey: Key.port) } }
    @Published var interval: Int { didSet { defaults.set(interval, forKey: Key.interval) } }
    @Published var showsPort: Bool { didSet { defaults.set(showsPort, forKey: Key.showsPort) } }

    /// Always in the list, even when idle. A port is never both pinned and hidden.
    @Published private(set) var pinnedPorts: Set<UInt16> { didSet { store(pinnedPorts, forKey: Key.pinnedPorts) } }
    @Published private(set) var hiddenPorts: Set<UInt16> { didSet { store(hiddenPorts, forKey: Key.hiddenPorts) } }

    private let defaults: UserDefaults

    private enum Key {
        static let port = "port"
        static let interval = "interval"
        static let showsPort = "showsPort"
        static let pinnedPorts = "pinnedPorts"
        static let hiddenPorts = "hiddenPorts"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Read as text, so that values written with `defaults write` count too.
        port = defaults.string(forKey: Key.port).flatMap(Self.port(from:)) ?? Self.defaultPort
        let interval = defaults.string(forKey: Key.interval).flatMap { Int($0) }
        self.interval = interval.flatMap { Self.intervals.contains($0) ? $0 : nil } ?? Self.defaultInterval
        showsPort = defaults.object(forKey: Key.showsPort) as? Bool ?? true
        let pinned = Self.ports(forKey: Key.pinnedPorts, in: defaults)
        pinnedPorts = pinned
        hiddenPorts = Self.ports(forKey: Key.hiddenPorts, in: defaults).subtracting(pinned)
    }

    func setPinned(_ isPinned: Bool, port: UInt16) {
        if isPinned {
            hiddenPorts.remove(port)
            pinnedPorts.insert(port)
        } else {
            pinnedPorts.remove(port)
        }
    }

    func setHidden(_ isHidden: Bool, port: UInt16) {
        if isHidden {
            pinnedPorts.remove(port)
            hiddenPorts.insert(port)
        } else {
            hiddenPorts.remove(port)
        }
    }

    private func store(_ ports: Set<UInt16>, forKey key: String) {
        defaults.set(ports.sorted().map(Int.init), forKey: key)
    }

    private static func ports(forKey key: String, in defaults: UserDefaults) -> Set<UInt16> {
        Set((defaults.array(forKey: key) ?? []).compactMap { port(from: "\($0)") })
    }

    /// Returns nil unless the text is a port from 1 to 65535.
    static func port(from text: String) -> UInt16? {
        UInt16(text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0 > 0 ? $0 : nil }
    }
}
