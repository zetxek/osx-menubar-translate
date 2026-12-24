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

import Foundation
import NaturalLanguage
import Translation

/// The two languages that the "Replace with Translation" service switches between.
///
/// Text in one is translated into the other, so a single shortcut covers both reading a
/// message and writing the answer, with nothing to choose each time.
@available(macOS 13.0, *)
struct LanguagePair: Equatable {
    var first: Locale.Language
    var second: Locale.Language

    /// The direction for `text`: from the language of the pair it is written in, to the other.
    ///
    /// Detection only chooses between the two languages of the pair. Left free, it often takes
    /// short Danish text for Norwegian, and the text would then not match either language.
    func direction(for text: String) -> (source: Locale.Language, target: Locale.Language) {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [first, second].compactMap(Self.recognizerLanguage)
        recognizer.processString(text)

        if let detected = recognizer.dominantLanguage, detected == Self.recognizerLanguage(second) {
            return (second, first)
        }
        return (first, second)
    }

    /// The recognizer names languages without a region ("en", not "en-GB"), and Chinese by script.
    private static func recognizerLanguage(_ language: Locale.Language) -> NLLanguage? {
        guard let code = language.languageCode?.identifier else { return nil }
        if code == "zh" {
            return language.script == .hanTraditional ? .traditionalChinese : .simplifiedChinese
        }
        return NLLanguage(rawValue: code)
    }
}

/// What the user chose in Settings. Off until they turn it on.
enum PrivateTranslationPreferences {
    private static let enabledKey = "PrivateTranslationEnabled"
    private static let firstKey = "PrivateTranslationFirstLanguage"
    private static let secondKey = "PrivateTranslationSecondLanguage"

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: enabledKey)
    }

    static func setEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: enabledKey)
    }

    @available(macOS 13.0, *)
    static func pair(in defaults: UserDefaults = .standard,
                     preferredLanguages: [String] = Locale.preferredLanguages) -> LanguagePair {
        if let first = defaults.string(forKey: firstKey), let second = defaults.string(forKey: secondKey) {
            return LanguagePair(first: .init(identifier: first), second: .init(identifier: second))
        }
        return defaultPair(preferredLanguages: preferredLanguages)
    }

    @available(macOS 13.0, *)
    static func setPair(_ pair: LanguagePair, in defaults: UserDefaults = .standard) {
        defaults.set(pair.first.minimalIdentifier, forKey: firstKey)
        defaults.set(pair.second.minimalIdentifier, forKey: secondKey)
    }

    /// The first two different languages the user listed in System Settings, filled up with
    /// English and Spanish. Regions are dropped: they are rarely what tells two apart.
    @available(macOS 13.0, *)
    static func defaultPair(preferredLanguages: [String]) -> LanguagePair {
        var codes: [String] = []
        for identifier in preferredLanguages + ["en", "es"] {
            guard let code = Locale.Language(identifier: identifier).languageCode?.identifier,
                  !codes.contains(code) else { continue }
            codes.append(code)
        }
        return LanguagePair(first: .init(identifier: codes[0]), second: .init(identifier: codes[1]))
    }
}

/// Splits off the blank space around a selection, so that it survives the translation.
/// Double-clicking a word or dragging over a line often picks up a space or a line break,
/// and losing it would join the translation to the text around it.
struct PaddedText: Equatable {
    let leading: String
    let core: String
    let trailing: String

    init(_ text: String) {
        let blank: (Character) -> Bool = { $0.isWhitespace }
        leading = String(text.prefix(while: blank))
        let rest = text.dropFirst(leading.count)
        trailing = String(rest.reversed().prefix(while: blank).reversed())
        core = String(rest.dropLast(trailing.count))
    }

    func replacingCore(with text: String) -> String {
        leading + text + trailing
    }
}

/// Translates with the models that macOS keeps on this Mac.
@available(macOS 26.4, *)
enum PrivateTranslator {
    /// Danish, Swedish and Norwegian exist only in this strategy, which uses Apple Intelligence.
    /// Without Apple Intelligence it falls back to the smaller, downloaded models by itself.
    static let strategy = TranslationSession.Strategy.highFidelity

    static func supportedLanguages() async -> [Locale.Language] {
        await LanguageAvailability(preferredStrategy: strategy).supportedLanguages
    }

    /// The worst status of the two directions, because the service needs both.
    static func status(of pair: LanguagePair) async -> LanguageAvailability.Status {
        let availability = LanguageAvailability(preferredStrategy: strategy)
        let there = await availability.status(from: pair.first, to: pair.second)
        let back = await availability.status(from: pair.second, to: pair.first)
        if there == .unsupported || back == .unsupported { return .unsupported }
        if there == .installed && back == .installed { return .installed }
        return .supported
    }

    static func translate(_ text: String, using pair: LanguagePair) async throws -> String {
        let padded = PaddedText(text)
        let direction = pair.direction(for: padded.core)
        // This initializer never downloads or asks anything: it throws if a language is missing.
        let session = TranslationSession(installedSource: direction.source,
                                         target: direction.target,
                                         preferredStrategy: strategy)
        let response = try await session.translate(padded.core)
        return padded.replacingCore(with: response.targetText)
    }
}
