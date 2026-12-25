import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private lazy var settings = AppSettings(defaults: defaults)
    private lazy var monitor = PortMonitor(settings: settings)
    private var statusItemController: StatusItemController?
    #if DEBUG
    private var scenarioDriver: ScenarioDriver?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        let stop = StopController(settings: settings, monitor: monitor, stopper: ProcessStopper())
        let controller = StatusItemController(settings: settings, monitor: monitor, stop: stop, loginItem: LoginItem(service: .live))
        statusItemController = controller
        monitor.start()
        #if DEBUG
        scenarioDriver = ScenarioDriver(button: controller.button)
        #endif
    }

    // Quitting does not close the popover first, so a port still being typed is kept here.
    func applicationWillTerminate(_ notification: Notification) {
        statusItemController?.portEntry.finish()
    }

    private var defaults: UserDefaults {
        #if DEBUG
        // Recordings use their own settings, never the user's.
        if let suite = ProcessInfo.processInfo.environment["PORT_PULSE_DEFAULTS"], let defaults = UserDefaults(suiteName: suite) {
            return defaults
        }
        #endif
        return .standard
    }
}
