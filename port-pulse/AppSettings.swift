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

    private let defaults: UserDefaults

    private enum Key {
        static let port = "port"
        static let interval = "interval"
        static let showsPort = "showsPort"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Read as text, so that values written with `defaults write` count too.
        port = defaults.string(forKey: Key.port).flatMap(Self.port(from:)) ?? Self.defaultPort
        let interval = defaults.string(forKey: Key.interval).flatMap { Int($0) }
        self.interval = interval.flatMap { Self.intervals.contains($0) ? $0 : nil } ?? Self.defaultInterval
        showsPort = defaults.object(forKey: Key.showsPort) as? Bool ?? true
    }

    /// Returns nil unless the text is a port from 1 to 65535.
    static func port(from text: String) -> UInt16? {
        UInt16(text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0 > 0 ? $0 : nil }
    }
}
