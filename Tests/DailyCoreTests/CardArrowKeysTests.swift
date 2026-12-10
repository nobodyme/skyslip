import DailyCore
import XCTest

final class CardArrowKeysTests: XCTestCase {
    func testUpBringsTheNextCardByDefault() {
        let name = "daily-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let preferences = Preferences(defaults: defaults)
        XCTAssertEqual(preferences.cardArrowKeys, .upForNext)
        XCTAssertEqual(preferences.cardArrowKeys.move(for: .up), .next)
        XCTAssertEqual(preferences.cardArrowKeys.move(for: .down), .previous)
    }

    func testSwappingIsRemembered() {
        let name = "daily-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        Preferences(defaults: defaults).cardArrowKeys = .downForNext
        let reopened = Preferences(defaults: defaults)
        XCTAssertEqual(reopened.cardArrowKeys, .downForNext)
        XCTAssertEqual(reopened.cardArrowKeys.move(for: .down), .next)
        XCTAssertEqual(reopened.cardArrowKeys.move(for: .up), .previous)
        XCTAssertEqual(reopened.cardArrowKeys.swapped, .upForNext)
    }
}
