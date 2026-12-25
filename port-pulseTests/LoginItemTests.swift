import ServiceManagement
import XCTest
@testable import port_pulse

@MainActor
final class LoginItemTests: XCTestCase {
    /// Answers like macOS. `afterRegistering` is what the status becomes, `failure` is thrown after that.
    private final class FakeMac {
        var status = LoginItemService.Status.off
        var afterRegistering = LoginItemService.Status.on
        var failure: Error?
        var calls: [String] = []

        func service(unavailable: String? = nil) -> LoginItemService {
            LoginItemService(
                unavailable: unavailable,
                status: { self.calls.append("status"); return self.status },
                register: {
                    self.calls.append("register")
                    self.status = self.afterRegistering
                    if let failure = self.failure { throw failure }
                },
                unregister: {
                    self.calls.append("unregister")
                    if let failure = self.failure { throw failure }
                    self.status = .off
                },
                openSettings: { self.calls.append("settings") }
            )
        }
    }

    private struct Refused: LocalizedError { var errorDescription: String? { "refused" } }

    func testFollowsWhatMacOSSaysEachTimeTheMenuOpens() {
        let mac = FakeMac(), item = LoginItem(service: mac.service())
        item.menuWillOpen()
        XCTAssertEqual(item.status, .off)
        mac.status = .on
        item.menuWillOpen()
        XCTAssertEqual(item.status, .on)
    }

    func testTurnsOnAndOff() {
        let mac = FakeMac(), item = LoginItem(service: mac.service())
        item.setOn(true)
        XCTAssertEqual(item.status, .on)
        item.setOn(false)
        XCTAssertEqual(item.status, .off)
        XCTAssertNil(item.error)
        XCTAssertEqual(mac.calls, ["register", "status", "unregister", "status"])
    }

    // macOS throws here too, although the item is registered and only waits for the user.
    func testNeedingApprovalIsNotAnError() {
        let mac = FakeMac(), item = LoginItem(service: mac.service())
        mac.afterRegistering = .needsApproval
        mac.failure = Refused()
        item.setOn(true)
        XCTAssertEqual(item.status, .needsApproval)
        XCTAssertNil(item.error)
    }

    func testAFailureIsShownUntilTheMenuOpensAgain() {
        let mac = FakeMac(), item = LoginItem(service: mac.service())
        mac.afterRegistering = .off
        mac.failure = Refused()
        item.setOn(true)
        XCTAssertEqual(item.status, .off)
        XCTAssertEqual(item.error, "macOS did not change this. refused")
        item.menuWillOpen()
        XCTAssertNil(item.error)

        mac.status = .on
        item.setOn(false)
        XCTAssertEqual(item.status, .on)
        XCTAssertNotNil(item.error)
    }

    func testTurningOffWhatIsAlreadyGoneIsNotAnError() {
        let mac = FakeMac(), item = LoginItem(service: mac.service())
        mac.status = .on
        item.menuWillOpen()
        mac.status = .off
        mac.failure = Refused()
        item.setOn(false)
        XCTAssertEqual(item.status, .off)
        XCTAssertNil(item.error)
    }

    func testAChangeThatDidNothingIsAnErrorToo() {
        let mac = FakeMac(), item = LoginItem(service: mac.service())
        mac.afterRegistering = .off
        item.setOn(true)
        XCTAssertNotNil(item.error)
    }

    func testReadsTheStatusOfMacOS() {
        let expected: [(SMAppService.Status, LoginItemService.Status)] = [
            (.enabled, .on), (.requiresApproval, .needsApproval), (.notRegistered, .off), (.notFound, .off),
        ]
        for (status, result) in expected { XCTAssertEqual(LoginItemService.Status(status), result) }
    }

    func testDoesNotAskMacOSWhenUnavailable() {
        let mac = FakeMac(), item = LoginItem(service: mac.service(unavailable: "reason"))
        mac.status = .on
        item.menuWillOpen()
        item.setOn(true)
        XCTAssertEqual(item.status, .off)
        XCTAssertEqual(mac.calls, [])
    }

    func testKnowsATranslocatedApp() {
        XCTAssertTrue(LoginItemService.isTranslocated("/private/var/folders/x/T/AppTranslocation/1-2/d/port-pulse.app"))
        XCTAssertFalse(LoginItemService.isTranslocated("/Applications/port-pulse.app"))
    }

    // Running the tests, or the app from Xcode, must never add a login item.
    func testDebugBuildsNeverAskMacOS() {
        XCTAssertNotNil(LoginItemService.live.unavailable)
    }
}
