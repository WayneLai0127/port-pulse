import XCTest
@testable import port_pulse

@MainActor
final class StatusItemControllerTests: XCTestCase {
    private let ports = Ports([])
    private var monitor: PortMonitor!
    private var controller: StatusItemController!

    override func setUp() async throws {
        monitor = PortMonitor { [ports] in ports.value }
        controller = StatusItemController(monitor: monitor)
    }

    override func tearDown() async throws {
        controller.remove()
        controller = nil
    }

    func testItemFollowsTheMonitor() async {
        XCTAssertEqual(controller.button.title, "3000")
        XCTAssertEqual(controller.button.image?.accessibilityDescription, "UNKNOWN")

        monitor.setPort("8080")
        await show(.running)
        XCTAssertEqual(controller.button.title, "8080")
        XCTAssertEqual(controller.button.image?.accessibilityDescription, "RUNNING")
    }

    func testStatusColors() {
        XCTAssertEqual(StatusItemController.color(for: .unknown), .red)
        XCTAssertEqual(StatusItemController.color(for: .idle), .gray)
        XCTAssertEqual(StatusItemController.color(for: .running), .green)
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
        ports.value = status == .running ? [monitor.port] : []
        let shown = expectation(description: status.rawValue)
        shown.assertForOverFulfill = false
        let subscription = monitor.$status.sink { if $0 == status { shown.fulfill() } }
        monitor.check()
        await fulfillment(of: [shown], timeout: 2)
        subscription.cancel()
        await Task.yield()
    }
}
