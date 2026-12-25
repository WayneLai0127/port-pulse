import XCTest
@testable import port_pulse

@MainActor
final class AppSettingsTests: XCTestCase {
    func testDefaults() {
        let settings = AppSettings(defaults: temporaryDefaults())
        XCTAssertEqual(settings.port, 3000)
        XCTAssertEqual(settings.interval, 5)
        XCTAssertTrue(settings.showsPort)
    }

    func testKeepsChoicesBetweenLaunches() {
        let defaults = temporaryDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.port = 65535
        settings.interval = 30
        settings.showsPort = false

        let relaunched = AppSettings(defaults: defaults)
        XCTAssertEqual(relaunched.port, 65535)
        XCTAssertEqual(relaunched.interval, 30)
        XCTAssertFalse(relaunched.showsPort)
    }

    func testIgnoresStoredValuesItDoesNotOffer() {
        let stored: [[String: Any]] = [
            ["port": 0, "interval": 2.5], ["port": 65536, "interval": 7],
            ["port": -1, "interval": 0], ["port": "abc", "interval": "abc"],
        ]
        for values in stored {
            let defaults = temporaryDefaults()
            values.forEach { defaults.set($1, forKey: $0) }
            let settings = AppSettings(defaults: defaults)
            XCTAssertEqual(settings.port, 3000, "\(values)")
            XCTAssertEqual(settings.interval, 5, "\(values)")
        }
    }

    func testAcceptsValuesStoredAsText() {
        let defaults = temporaryDefaults()
        defaults.set("8080", forKey: "port")
        defaults.set("10", forKey: "interval")
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.port, 8080)
        XCTAssertEqual(settings.interval, 10)
    }

    func testReadsPortsFromText() {
        XCTAssertEqual(AppSettings.port(from: "1"), 1)
        XCTAssertEqual(AppSettings.port(from: " 8080\n"), 8080)
        XCTAssertEqual(AppSettings.port(from: "65535"), 65535)
        for text in ["", "0", "-1", "65536", "80a", "3 000", "3.0"] {
            XCTAssertNil(AppSettings.port(from: text), text)
        }
    }
}

extension XCTestCase {
    /// Settings storage of its own, removed after the test.
    func temporaryDefaults() -> UserDefaults {
        let suite = "port-pulse-tests-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite)!
    }
}

@MainActor
final class PortEntryTests: XCTestCase {
    func testOnlyAValidPortReachesTheSettings() {
        let settings = AppSettings(defaults: temporaryDefaults())
        let entry = PortEntry(settings: settings)
        for text in ["0", "65536", "", "abc"] {
            entry.text = text
            entry.commit()
            XCTAssertTrue(entry.isInvalid, text)
            XCTAssertEqual(settings.port, 3000, text)
        }
        entry.text = "8080"
        entry.commit()
        XCTAssertFalse(entry.isInvalid)
        XCTAssertEqual(settings.port, 8080)
    }
}
