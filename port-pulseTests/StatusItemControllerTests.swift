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
    // That only happened in the first popover of a process, once it had settled and another setting had changed.
    func testCheckboxFollowsTheSettingWhileThePopoverIsOpen() async throws {
        await show(.idle)
        await openPopover()
        try await Task.sleep(for: .seconds(1))
        settings.port = 38200
        settings.interval = 10
        await waitUntil { self.controller.button.title == "38200" }
        try await Task.sleep(for: .seconds(1))
        let ticked = try drawnBelowThePortField()

        settings.showsPort = false
        await waitUntil { self.controller.button.title == "" }
        try await waitUntilDrawn { $0 != ticked }

        settings.showsPort = true
        try await waitUntilDrawn { $0 == ticked }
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

    private func waitUntilDrawn(_ isExpected: (Data) -> Bool, line: UInt = #line) async throws {
        for _ in 0..<50 where try !isExpected(drawnBelowThePortField()) { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(try isExpected(drawnBelowThePortField()), "the popover still shows the old value", line: line)
    }

    /// The pixels of the open popover, without the port field and its blinking cursor.
    /// Accessibility values would be simpler, but SwiftUI has none on a Mac where nothing uses accessibility, such as a CI runner.
    private func drawnBelowThePortField() throws -> Data {
        let view = try XCTUnwrap(controller.popover.contentViewController?.view)
        let field = try XCTUnwrap(textField(in: view))
        let top = view.convert(field.bounds, from: field).maxY + 8
        let area = NSRect(x: 0, y: top, width: view.bounds.width, height: view.bounds.maxY - top)
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: area))
        view.cacheDisplay(in: area, to: bitmap)
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private func textField(in view: NSView) -> NSTextField? {
        (view as? NSTextField) ?? view.subviews.lazy.compactMap { self.textField(in: $0) }.first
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
