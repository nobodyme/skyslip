import DailyCore
import XCTest

final class TextSizeTests: XCTestCase {
    private func preferences() -> Preferences {
        let name = "daily-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return Preferences(defaults: defaults)
    }

    func testLargeIsTheDefaultAndChangesNothing() {
        XCTAssertEqual(preferences().textSize, .large)
        for size: Double in [10, 11.5, 12, 14, 16, 18.5, 21, 30] {
            XCTAssertEqual(TextSize.large.points(size), size)
            XCTAssertEqual(TextSize.large.spacing(size), size)
        }
    }

    func testAChoiceIsRemembered() {
        let first = preferences()
        first.textSize = .small
        XCTAssertEqual(first.textSize, .small)
    }

    func testEachStepIsSmallerToTheHalfPoint() {
        // List text, a card's headline, a card's gist
        XCTAssertEqual([TextSize.large, .medium, .small].map { $0.points(16) }, [16, 14.5, 13])
        XCTAssertEqual([TextSize.large, .medium, .small].map { $0.points(21) }, [21, 19, 17])
        XCTAssertEqual([TextSize.large, .medium, .small].map { $0.points(19) }, [19, 17, 15])
        XCTAssertEqual(TextSize.medium.spacing(32), 29)
        XCTAssertEqual(TextSize.small.spacing(6.5), 5)
    }

    func testTextNeverGoesBelowTheLabelsAroundIt() {
        // The peek's 14pt story and 12pt @handle, at Small
        XCTAssertEqual(TextSize.small.points(14), 12)
        XCTAssertEqual(TextSize.small.points(12), 12)
        // Already under the floor at Large: kept as it is, never made bigger
        XCTAssertEqual(TextSize.small.points(11.5), 11.5)
        // Gaps have no floor
        XCTAssertEqual(TextSize.small.spacing(3), 2.5)
    }

    func testStepsStopAtEachEnd() {
        XCTAssertEqual(TextSize.large.smaller, .medium)
        XCTAssertEqual(TextSize.medium.smaller, .small)
        XCTAssertNil(TextSize.small.smaller)
        XCTAssertEqual(TextSize.small.bigger, .medium)
        XCTAssertEqual(TextSize.medium.bigger, .large)
        XCTAssertNil(TextSize.large.bigger)
    }

    func testShortcutsFollowTheTypedCharacter() {
        // US keyboard: ⌘= (⌘+ without shift), ⌘⇧= and ⌘−
        XCTAssertEqual(TextSize.shortcutStep(keyCode: 24, characters: "="), 1)
        XCTAssertEqual(TextSize.shortcutStep(keyCode: 24, characters: "+"), 1)
        XCTAssertEqual(TextSize.shortcutStep(keyCode: 27, characters: "-"), -1)
        // Keypad
        XCTAssertEqual(TextSize.shortcutStep(keyCode: 69, characters: "+"), 1)
        XCTAssertEqual(TextSize.shortcutStep(keyCode: 78, characters: "-"), -1)
        // German: + has its own key; the US = key types ´, and US − types ß
        XCTAssertEqual(TextSize.shortcutStep(keyCode: 30, characters: "+"), 1)
        XCTAssertNil(TextSize.shortcutStep(keyCode: 24, characters: "´"))
        XCTAssertNil(TextSize.shortcutStep(keyCode: 27, characters: "ß"))
        // Other ⌘ shortcuts pass through
        XCTAssertNil(TextSize.shortcutStep(keyCode: 8, characters: "c"))
        XCTAssertNil(TextSize.shortcutStep(keyCode: 12, characters: "q"))
    }

    func testMenuListsBiggestFirst() {
        XCTAssertEqual(TextSize.menuOrder.map(\.title), ["Large", "Medium", "Small"])
        XCTAssertEqual(Set(TextSize.menuOrder), Set(TextSize.allCases))
    }

    func testPromptSizesStepDownWithTheText() {
        let short = String(repeating: "a", count: 100)
        XCTAssertEqual(PromptType.of(short), PromptType(size: 19, lineHeight: 1.4))
        XCTAssertEqual(PromptType.of(short, textSize: .medium), PromptType(size: 17, lineHeight: 1.4))
        XCTAssertEqual(PromptType.of(short, textSize: .small), PromptType(size: 15, lineHeight: 1.4))
        let long = String(repeating: "a", count: 400)
        XCTAssertEqual(PromptType.of(long, textSize: .small), PromptType(size: 12, lineHeight: 1.52))
    }
}
