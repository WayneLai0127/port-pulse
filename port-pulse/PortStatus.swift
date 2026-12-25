import AppKit

enum PortStatus: String {
    case unknown = "UNKNOWN"
    case idle = "IDLE"
    case running = "RUNNING"

    var text: String {
        switch self {
        case .unknown: "Couldn't check"
        case .idle: "Nothing is listening"
        case .running: "Running"
        }
    }

    /// Each state has its own shape, so it can be told apart without colour.
    var symbolName: String {
        switch self {
        case .unknown: "exclamationmark.circle"
        case .idle: "circle"
        case .running: "circle.fill"
        }
    }

    var color: NSColor {
        switch self {
        case .unknown: .systemOrange
        case .idle: .systemGray
        case .running: .systemGreen
        }
    }
}
