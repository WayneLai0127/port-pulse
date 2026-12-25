import XCTest
@testable import port_pulse

@MainActor
final class StatusItemControllerTests: XCTestCase {
    private let ports = Ports([])
    private var settings: AppSettings!
    private var monitor: PortMonitor!
    private var controller: StatusItemController!

    override func setUp() async throws {
        settings = AppSettings(defaults: temporaryDefaults())
        monitor = PortMonitor(settings: settings, table: ports.table)
        controller = StatusItemController(
            settings: settings, monitor: monitor,
            stop: StopController(settings: settings, monitor: monitor, stopper: World().stopper), loginItem: LoginItem(service: .live)
        )
    }

    override func tearDown() async throws {
        controller.remove()
        controller = nil
    }

    func testItemFollowsTheMonitor() async {
        XCTAssertEqual(controller.button.title, "3000")
        XCTAssertEqual(controller.button.toolTip, "Port 3000: Checking…")

        settings.port = 8080
        await show(.running)
        await waitUntil { self.controller.button.title == "8080" }
        XCTAssertEqual(controller.button.toolTip, "Port 8080: Running")
        XCTAssertEqual(controller.button.accessibilityLabel(), "Port 8080: Running")
    }

    func testHidingThePortKeepsItInTheDescription() async {
        await show(.idle)
        settings.showsPort = false
        await waitUntil { self.controller.button.title == "" }
        XCTAssertEqual(controller.button.imagePosition, .imageOnly)
        XCTAssertEqual(controller.button.accessibilityLabel(), "Port 3000: Nothing is listening")

        settings.showsPort = true
        await waitUntil { self.controller.button.title == "3000" }
    }

    // The item changes size with the setting, which used to redraw the popover with the old value.
    func testCheckboxFollowsTheSettingWhileThePopoverIsOpen() async throws {
        await show(.idle)
        await openPopover()
        for _ in 0..<300 where shown("showsPort") == nil { try await Task.sleep(for: .milliseconds(10)) }
        guard shown("showsPort") == "1" else { return XCTFail("no checkbox: \(diagnosis)") }

        // Only happens after another setting has changed.
        settings.port = 38200
        settings.interval = 10
        await waitUntil { self.shown("port") != nil && self.controller.button.title == "38200" }
        await waitUntilStill("showsPort")
        XCTAssertTrue(ScenarioDriver.clickControl("showsPort"))
        await waitUntil { self.controller.button.title == "" }
        await waitUntil { self.shown("showsPort") == "0" }
    }

    func testClosingThePopoverDropsARefusedPort() async throws {
        await openPopover()
        controller.portEntry.text = "0"
        controller.portEntry.commit()
        XCTAssertTrue(controller.portEntry.isInvalid)

        controller.popover.close()
        await waitUntil { !self.controller.portEntry.isInvalid }
        XCTAssertEqual(controller.portEntry.text, "3000")
        XCTAssertEqual(settings.port, 3000)
    }

    func testClosingThePopoverKeepsAValidPort() async {
        await openPopover()
        controller.portEntry.text = "8080"
        controller.popover.close()
        await waitUntil { self.settings.port == 8080 }
    }

    private func openPopover() async {
        await waitUntil {
            // A new item cannot show a popover until the menu bar has placed it.
            if !self.controller.popover.isShown { self.controller.togglePopover() }
            return self.controller.popover.isShown
        }
    }

    /// Waits until the control has stopped moving with the popover, so that a click hits it.
    private func waitUntilStill(_ identifier: String) async {
        var frames: [NSRect] = []
        await waitUntil {
            guard let frame = self.control(identifier)?.frame else { return false }
            frames.append(frame)
            return frames.count > 30 && Set(frames.suffix(30).map(NSStringFromRect)).count == 1
        }
    }

    private func control(_ identifier: String) -> (frame: NSRect, value: String)? {
        ScenarioDriver.control(identifier, in: controller.popover.contentViewController?.view.window?.contentView)
    }

    private var diagnosis: String {
        let window = controller.popover.contentViewController?.view.window
        func outline(_ element: Any, _ depth: Int = 0) -> String {
            guard depth < 6, let object = element as? NSObject else { return "" }
            let children = object.responds(to: Selector(("accessibilityChildren"))) ? object.value(forKey: "accessibilityChildren") as? [Any] ?? [] : []
            return "\(type(of: object))[\(children.map { outline($0, depth + 1) }.joined(separator: ","))]"
        }
        return """
        shown \(controller.popover.isShown), window \(String(describing: window?.frame)) visible \(String(describing: window?.isVisible)), \
        item \(String(describing: controller.button.window?.frame)), active \(NSApp.isActive), screens \(NSScreen.screens.map(\.frame)), \
        tree \(window?.contentView.map { outline($0) } ?? "none")
        """
    }

    /// What the open popover draws, not what the settings say.
    private func shown(_ identifier: String) -> String? {
        control(identifier)?.value
    }

    func testEveryStatusHasItsOwnShape() {
        let shapes = [PortStatus.unknown, .idle, .running].map(\.symbolName)
        XCTAssertEqual(Set(shapes).count, 3)
        for shape in shapes { XCTAssertNotNil(NSImage(systemSymbolName: shape, accessibilityDescription: nil), shape) }
    }

    // Recordings show this render instead of the menu bar, so it must follow the real button.
    func testLiveRenderFollowsTheButton() async throws {
        let mirror = ItemMirrorPanel(button: controller.button)
        defer { mirror.close() }

        await show(.idle)
        mirror.refresh()
        let idle = try XCTUnwrap(mirror.image?.tiffRepresentation)
        mirror.refresh()
        XCTAssertEqual(mirror.image?.tiffRepresentation, idle, "the same button must render the same pixels")

        await show(.running)
        mirror.refresh()
        let running = try XCTUnwrap(mirror.image?.tiffRepresentation)
        XCTAssertNotEqual(running, idle, "a new icon must show up in the render")

        controller.button.title = "1"
        mirror.refresh()
        XCTAssertNotEqual(mirror.image?.tiffRepresentation, running, "a new title must show up in the render")
    }

    private func show(_ status: PortStatus) async {
        ports.value = status == .running ? [settings.port] : []
        monitor.check()
        await waitUntil { self.monitor.status == status }
    }
}
