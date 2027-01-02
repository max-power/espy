import XCTest
@testable import ESPyCore

final class EarlierSettingsTests: XCTestCase {
    func testCopiesOnceAndKeepsNewerChoices() throws {
        let old = "espy-tests-old-\(UUID().uuidString)", new = "espy-tests-new-\(UUID().uuidString)"
        let earlier = try XCTUnwrap(UserDefaults(suiteName: old))
        let current = try XCTUnwrap(UserDefaults(suiteName: new))
        defer {
            earlier.removePersistentDomain(forName: old)
            current.removePersistentDomain(forName: new)
        }
        earlier.set(921_600, forKey: "baud")
        earlier.set("black", forKey: "boardColor")
        current.set("red", forKey: "boardColor")

        EarlierSettings.adopt(from: old, into: current)
        XCTAssertEqual(current.integer(forKey: "baud"), 921_600)
        XCTAssertEqual(current.string(forKey: "boardColor"), "red")

        current.removeObject(forKey: "baud")
        EarlierSettings.adopt(from: old, into: current)
        XCTAssertNil(current.object(forKey: "baud"), "a second run must not bring old settings back")
        XCTAssertEqual(earlier.integer(forKey: "baud"), 921_600)
    }
}
