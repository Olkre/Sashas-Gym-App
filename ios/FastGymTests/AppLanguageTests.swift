import XCTest
@testable import FastGym

final class AppLanguageTests: XCTestCase {
    func testExplicitLanguageOverridesAndPersists() {
        let previous = AppLanguage.current
        defer { AppLanguage.current = previous }

        AppLanguage.current = .ukrainian
        XCTAssertEqual(AppLanguage.current, .ukrainian)
        XCTAssertEqual(AppLanguage.text("Language"), "Мова")
        XCTAssertEqual(AppLanguage.text("Missing translation"), "Missing translation")

        AppLanguage.current = .english
        XCTAssertEqual(AppLanguage.current, .english)
        XCTAssertEqual(AppLanguage.text("Language"), "Language")
    }

    func testUkrainianCountForms() {
        let previous = AppLanguage.current
        defer { AppLanguage.current = previous }
        AppLanguage.current = .ukrainian
        let unit = { (count: Int) in
            AppLanguage.countUnit(count, english: ("day", "days"), ukrainian: ("день", "дні", "днів"))
        }
        XCTAssertEqual(unit(1), "день")
        XCTAssertEqual(unit(2), "дні")
        XCTAssertEqual(unit(11), "днів")
        XCTAssertEqual(unit(21), "день")
    }
}
