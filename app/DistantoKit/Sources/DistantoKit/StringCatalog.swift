public import Foundation

/// Reads the app's string catalog (`Localizable.xcstrings`, the file Xcode compiles for macOS) to
/// translate `LocalizedText` where there is no compiled catalog (Linux). It reads what the app's
/// catalog uses: plain translations and plural variations by one number.
public struct StringCatalog: Sendable {
    let sourceLanguage: String
    let strings: [String: Entry]

    struct File: Decodable {
        var sourceLanguage: String
        var strings: [String: Entry]
    }

    struct Entry: Decodable, Sendable {
        var localizations: [String: Localization]?
    }

    struct Localization: Decodable, Sendable {
        var stringUnit: Unit?
        var variations: Variations?
    }

    struct Variations: Decodable, Sendable {
        var plural: [String: Variation]?
    }

    struct Variation: Decodable, Sendable {
        var stringUnit: Unit?
    }

    struct Unit: Decodable, Sendable {
        var state: String?
        var value: String

        /// What Xcode compiles into the macOS app: a finished, non-empty translation.
        var finished: String? { state == "translated" && !value.isEmpty ? value : nil }
    }

    public init(data: Data) throws {
        let file = try JSONDecoder().decode(File.self, from: data)
        sourceLanguage = file.sourceLanguage
        strings = file.strings
    }

    public init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url))
    }

    /// The languages the catalog has translations in, with its source language.
    public var languages: Set<String> {
        Set(strings.values.flatMap { $0.localizations.map { Array($0.keys) } ?? [] }).union([sourceLanguage])
    }

    /// The app's language: the first preferred one the catalog has (`cs-CZ`, `cs_CZ.UTF-8` → `cs`),
    /// otherwise the source language.
    public func language(preferring preferred: [String]) -> String {
        let available = languages
        return preferred.lazy.map(Self.baseLanguage).first(where: available.contains) ?? sourceLanguage
    }

    static func baseLanguage(_ identifier: String) -> String {
        String(identifier.prefix { $0.isLetter }).lowercased()
    }

    /// The text in `language`; a text not translated into it is shown in the source language.
    public func string(_ text: LocalizedText, language: String) -> String {
        text.resolved { string($0, language: language) }.filling(
            format(text.key, language: language, count: text.count))
    }

    func format(_ key: String, language: String, count: Int?) -> String {
        for candidate in [language, sourceLanguage] {
            guard let localization = strings[key]?.localizations?[candidate] else { continue }
            if let value = localization.stringUnit?.finished { return value }
            if let plural = localization.variations?.plural {
                let category = Self.pluralCategory(count ?? 0, language: candidate)
                if let value = (plural[category] ?? plural["other"])?.stringUnit?.finished { return value }
            }
        }
        return key  // the key is the English text
    }

    /// The plural form of a whole number (CLDR rules of the app's languages; others use English).
    static func pluralCategory(_ count: Int, language: String) -> String {
        switch language {
        case "cs", "sk":
            switch count {
            case 1: "one"
            case 2...4: "few"
            default: "other"  // "many" is only for fractions
            }
        default:
            count == 1 ? "one" : "other"
        }
    }
}
