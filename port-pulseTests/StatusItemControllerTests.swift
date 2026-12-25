import XCTest
@testable import port_pulse

@MainActor
final class StatusItemControllerTests: XCTestCase {
    private var monitor: PortMonitor!
    private var controller: StatusItemController!

    override func setUp() async throws {
        monitor = PortMonitor()
        controller = StatusItemController(monitor: monitor)
    }

    override func tearDown() async throws {
        controller.remove()
        controller = nil
    }

    func testItemFollowsTheMonitor() {
        XCTAssertEqual(controller.button.title, "3000")
        XCTAssertEqual(controller.button.image?.accessibilityDescription, "UNKNOWN")

        monitor.portNum = 8080
        monitor.portStatusCode = "RUNNING"
        XCTAssertEqual(controller.button.title, "8080")
        XCTAssertEqual(controller.button.image?.accessibilityDescription, "RUNNING")
    }

    func testStatusColors() {
        XCTAssertEqual(StatusItemController.color(for: "UNKNOWN"), .red)
        XCTAssertEqual(StatusItemController.color(for: "IDLE"), .gray)
        XCTAssertEqual(StatusItemController.color(for: "RUNNING"), .green)
        XCTAssertEqual(StatusItemController.color(for: "anything else"), .red)
    }

    // Recordings show this render instead of the menu bar, so it must follow the real button.
    func testLiveRenderFollowsTheButton() throws {
        let mirror = ItemMirrorPanel(button: controller.button)
        defer { mirror.close() }

        monitor.portStatusCode = "IDLE"
        mirror.refresh()
        let idle = try XCTUnwrap(mirror.image?.tiffRepresentation)
        mirror.refresh()
        XCTAssertEqual(mirror.image?.tiffRepresentation, idle, "the same button must render the same pixels")

        monitor.portStatusCode = "RUNNING"
        mirror.refresh()
        let running = try XCTUnwrap(mirror.image?.tiffRepresentation)
        XCTAssertNotEqual(running, idle, "a new icon must show up in the render")

        controller.button.title = "1"
        mirror.refresh()
        XCTAssertNotEqual(mirror.image?.tiffRepresentation, running, "a new title must show up in the render")
    }
}
