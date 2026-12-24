/*
* Copyright (c) 2015 Adrián Moreno Peña
* Permission is hereby granted, free of charge, to any person obtaining a copy
* of this software and associated documentation files (the "Software"), to deal
* in the Software without restriction, including without limitation the rights
* to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
* copies of the Software, and to permit persons to whom the Software is
* furnished to do so, subject to the following conditions:
*
* The above copyright notice and this permission notice shall be included in
* all copies or substantial portions of the Software.
*
* THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
* IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
* FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
* AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
* LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
* OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
* THE SOFTWARE.
*/

import XCTest
@testable import Translate_Menu

@available(macOS 13.0, *)
final class PrivateTranslationTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "PrivateTranslationTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private func pair(_ first: String, _ second: String) -> LanguagePair {
        LanguagePair(first: .init(identifier: first), second: .init(identifier: second))
    }

    func test_direction_goesFromTheLanguageOfTheTextToTheOther() {
        let danishEnglish = pair("da", "en")

        let fromDanish = danishEnglish.direction(for: "Jeg kommer lidt senere i dag, fordi toget er forsinket.")
        XCTAssertEqual(fromDanish.source.minimalIdentifier, "da")
        XCTAssertEqual(fromDanish.target.minimalIdentifier, "en")

        let fromEnglish = danishEnglish.direction(for: "I will be a bit late today because the train is delayed.")
        XCTAssertEqual(fromEnglish.source.minimalIdentifier, "en")
        XCTAssertEqual(fromEnglish.target.minimalIdentifier, "da")
    }

    func test_direction_worksWithARegion() {
        let direction = pair("en-GB", "es-MX").direction(for: "¿Puedes revisar este cambio cuando tengas tiempo?")

        XCTAssertEqual(direction.source.languageCode?.identifier, "es")
        XCTAssertEqual(direction.target.languageCode?.identifier, "en")
    }

    func test_defaultPair_usesTheFirstTwoDifferentLanguages() {
        XCTAssertEqual(PrivateTranslationPreferences.defaultPair(preferredLanguages: ["en-DK", "en-GB", "da-DK"]),
                       pair("en", "da"))
    }

    func test_defaultPair_fillsUpWhenThereIsOnlyOneLanguage() {
        XCTAssertEqual(PrivateTranslationPreferences.defaultPair(preferredLanguages: ["da-DK"]), pair("da", "en"))
        XCTAssertEqual(PrivateTranslationPreferences.defaultPair(preferredLanguages: ["en-US"]), pair("en", "es"))
    }

    func test_preferences_areOffUntilTurnedOn() {
        XCTAssertFalse(PrivateTranslationPreferences.isEnabled(in: defaults))
        PrivateTranslationPreferences.setEnabled(true, in: defaults)
        XCTAssertTrue(PrivateTranslationPreferences.isEnabled(in: defaults))
    }

    func test_preferences_rememberThePair() {
        PrivateTranslationPreferences.setPair(pair("es", "da"), in: defaults)

        XCTAssertEqual(PrivateTranslationPreferences.pair(in: defaults, preferredLanguages: ["en"]), pair("es", "da"))
    }

    func test_paddedText_keepsTheSpaceAroundTheSelection() {
        let text = PaddedText("  hej med dig \n")

        XCTAssertEqual(text.core, "hej med dig")
        XCTAssertEqual(text.replacingCore(with: "hello"), "  hello \n")
    }

    /// Translates for real, so it runs only on a Mac that has both languages ready.
    func test_translate_danishToEnglishAndBack() async throws {
        guard #available(macOS 26.4, *) else { throw XCTSkip("needs macOS 26.4") }
        let danishEnglish = pair("da", "en")
        guard await PrivateTranslator.status(of: danishEnglish) == .installed else {
            throw XCTSkip("Danish and English are not ready on this Mac")
        }

        let english = try await PrivateTranslator.translate("Toget er forsinket.\n", using: danishEnglish)
        XCTAssertTrue(english.lowercased().contains("train"), english)
        XCTAssertTrue(english.hasSuffix("\n"))

        let danish = try await PrivateTranslator.translate("The train is delayed.", using: danishEnglish)
        XCTAssertTrue(danish.lowercased().contains("tog"), danish)
    }
}
