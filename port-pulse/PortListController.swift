import Combine
import Foundation

/// What the user does with the list of other ports while the menu is open.
@MainActor
final class PortListController: ObservableObject {
    @Published var showsBackground = false
    @Published var showsHidden = false
    @Published private(set) var recent: Set<UInt16> = []

    private let settings: AppSettings
    private let monitor: PortMonitor
    private let portEntry: PortEntry
    private let stop: StopController
    private var isOpen = false
    private var subscription: AnyCancellable?

    init(settings: AppSettings, monitor: PortMonitor, portEntry: PortEntry, stop: StopController) {
        self.settings = settings
        self.monitor = monitor
        self.portEntry = portEntry
        self.stop = stop
        subscription = settings.$port.removeDuplicates().scan((settings.port, settings.port)) { ($0.1, $1) }
            .sink { [weak self] previous, port in
                guard let self, isOpen, previous != port else { return }
                recent.insert(previous)
            }
    }

    func menuWillOpen() {
        isOpen = true
        monitor.listsAllPorts = true
    }

    func menuDidClose() {
        isOpen = false
        monitor.listsAllPorts = false
        recent = []
        showsBackground = false
        showsHidden = false
    }

    /// Not while a process is stopping, because that would drop the outcome.
    func watch(_ port: UInt16) {
        guard stop.stopping == nil else { return }
        settings.port = port
        portEntry.showCurrentPort()
    }
}
