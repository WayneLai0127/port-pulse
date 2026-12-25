import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let monitor = PortMonitor()
    private var statusItemController: StatusItemController?
    #if DEBUG
    private var scenarioDriver: ScenarioDriver?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = StatusItemController(monitor: monitor)
        statusItemController = controller
        monitor.start()
        #if DEBUG
        scenarioDriver = ScenarioDriver(button: controller.button)
        #endif
    }
}
