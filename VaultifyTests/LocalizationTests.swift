import XCTest
@testable import Vaultify

/// Every language has every key, with the same format placeholders as English.
final class LocalizationTests: XCTestCase {
    private let languages = ["en", "ru", "uk", "cs", "de", "pl"]

    private func table(_ language: String) throws -> [String: String] {
        let bundle = Bundle(for: AppEnvironment.self)
        let url = try XCTUnwrap(bundle.url(forResource: "Localizable", withExtension: "strings",
                                           subdirectory: nil, localization: language), language)
        return try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String], language)
    }

    private func placeholders(_ text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: "%(?:\\d+\\$)?(?:ld|lu|d|@|f|\\.\\d+f)")
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map {
            String(text[Range($0.range, in: text)!]).replacingOccurrences(of: #"\d+\$"#, with: "", options: .regularExpression)
        }.sorted()
    }

    func testAllLanguagesComplete() throws {
        let english = try table("en")
        XCTAssertGreaterThan(english.count, 400)
        for language in languages.dropFirst() {
            let other = try table(language)
            XCTAssertEqual(Set(other.keys), Set(english.keys), "keys differ in \(language)")
            for (key, value) in english {
                guard let translated = other[key] else { continue }
                XCTAssertFalse(translated.isEmpty, "\(language): \(key) empty")
                XCTAssertEqual(placeholders(translated), placeholders(value), "\(language): \(key)")
            }
        }
    }
}
