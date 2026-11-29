public import Foundation

/// A text of the app's string catalog (`Localizable.xcstrings`) with its arguments. The shared code
/// says what to show; each app turns it into the user's language: the macOS app through its compiled
/// catalog, the Linux app through `StringCatalog` reading the same file. So every text and its
/// translations exist exactly once.
///
/// The key is made as SwiftUI makes it from a string literal: `"Expires in \(days) days"` is the key
/// `Expires in %lld days` with the argument `days`, and an interpolated string becomes `%@`.
public struct LocalizedText: Hashable, Sendable, ExpressibleByStringInterpolation {
    public indirect enum Argument: Hashable, Sendable {
        case text(String)
        case number(Int)
        /// Another text of the catalog, translated into the same language before it is put in.
        case localized(LocalizedText)
    }

    /// The key in the catalog (the English text with `%@` / `%lld` placeholders).
    public let key: String
    public let arguments: [Argument]

    public init(key: String, arguments: [Argument] = []) {
        self.key = key
        self.arguments = arguments
    }

    /// A text shown as it is (a name, not in the catalog): both apps leave the key `%@` untranslated.
    public static func verbatim(_ text: String) -> LocalizedText {
        LocalizedText(key: "%@", arguments: [.text(text)])
    }

    public init(stringLiteral value: String) {
        self.init(key: value)
    }

    public init(stringInterpolation: Interpolation) {
        self.init(key: stringInterpolation.key, arguments: stringInterpolation.arguments)
    }

    public struct Interpolation: StringInterpolationProtocol {
        var key = ""
        var arguments: [Argument] = []

        public init(literalCapacity: Int, interpolationCount _: Int) {
            key.reserveCapacity(literalCapacity)
        }

        /// As in SwiftUI: a literal percent sign next to placeholders is written `%%` in the key.
        public mutating func appendLiteral(_ literal: String) {
            key += literal.replacingOccurrences(of: "%", with: "%%")
        }

        public mutating func appendInterpolation(_ value: String) {
            key += "%@"
            arguments.append(.text(value))
        }

        public mutating func appendInterpolation(_ value: Int) {
            key += "%lld"
            arguments.append(.number(value))
        }

        /// A text inside a text: `"A reconnection attempt failed: \(failure.title)"`.
        public mutating func appendInterpolation(_ value: LocalizedText) {
            key += "%@"
            arguments.append(.localized(value))
        }
    }

    /// The number that chooses the plural form (the catalog's variations have one number).
    var count: Int? {
        arguments.lazy.compactMap { if case .number(let value) = $0 { value } else { nil } }.first
    }

    /// `format` (the translation of the key) with the arguments put in: `%@`, `%lld`, `%d` in
    /// order, `%1$@` and the like by position, `%%` as a percent sign.
    func filling(_ format: String) -> String {
        var result = ""
        var next = 0
        var rest = Substring(format)
        while let percent = rest.firstIndex(of: "%") {
            result += rest[..<percent]
            rest = rest[rest.index(after: percent)...]
            if rest.first == "%" {
                result += "%"
                rest = rest.dropFirst()
                continue
            }
            var position: Int?
            if let dollar = rest.firstIndex(of: "$"), let index = Int(rest[..<dollar]) {
                position = index - 1
                rest = rest[rest.index(after: dollar)...]
            }
            guard let specifier = Self.specifiers.first(where: rest.hasPrefix) else {
                result += "%"  // not a placeholder of ours: keep it as written
                continue
            }
            rest = rest.dropFirst(specifier.count)
            let index = position ?? next
            next = index + 1
            switch arguments.indices.contains(index) ? arguments[index] : nil {
            case .text(let value)?: result += value
            case .number(let value)?: result += String(value)
            case .localized(let text)?: result += text.key  // not translated yet: see `resolved`
            case nil: result += "%" + specifier
            }
        }
        return result + rest
    }

    /// The texts inside this one translated by `translate` (`.localized` → `.text`).
    public func resolved(_ translate: (LocalizedText) -> String) -> LocalizedText {
        LocalizedText(
            key: key,
            arguments: arguments.map {
                if case .localized(let text) = $0 { .text(translate(text)) } else { $0 }
            })
    }

    /// Longest first, so `lld` is not read as `l`.
    static let specifiers = ["lld", "llu", "ld", "lu", "@", "d", "u"]
}

extension Locale {
    /// For dates and numbers next to the texts: the language the texts are shown in (not the
    /// system's, the app may have its own), with the region's conventions.
    public static func texts(in language: String, region: Locale.Region? = Locale.current.region) -> Locale {
        var components = Locale.Components(identifier: language)
        components.region = region
        return Locale(components: components)
    }
}

#if canImport(Darwin)
    extension LocalizedText {
        /// The text through a compiled catalog (the macOS app: its main bundle). The plural form follows
        /// `language`, the language the text was translated into – not the region's locale (Czech text
        /// with an American region would otherwise read "3 dní" instead of "3 dny").
        public func translated(bundle: Bundle, language: String) -> String {
            let format = bundle.localizedString(forKey: key, value: nil, table: nil)
            let values: [any CVarArg] = resolved { $0.translated(bundle: bundle, language: language) }.arguments.map {
                switch $0 {
                case .text(let value): value
                case .number(let value): value
                case .localized(let text): text.key  // resolved above
                }
            }
            guard !values.isEmpty else { return format }
            return String(format: format, locale: Locale(identifier: language), arguments: values)
        }
    }
#endif
