import Foundation

/// The port being typed, which only reaches the settings when it is valid.
@MainActor
final class PortEntry: ObservableObject {
    @Published var text: String
    @Published private(set) var isInvalid = false

    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        text = String(settings.port)
    }

    func commit() {
        let port = AppSettings.port(from: text)
        isInvalid = port == nil
        if let port, port != settings.port { settings.port = port }
    }

    /// Closing the menu keeps a valid port and drops an invalid one.
    func finish() {
        commit()
        showCurrentPort()
    }

    /// Drops what was typed.
    func showCurrentPort() {
        text = String(settings.port)
        isInvalid = false
    }
}
