import Foundation
import Testing

@testable import DistantoKit

struct AppCommandTextsTests {
    @Test func shortcutsUseTheClientModifiers() {
        #if os(macOS)
            #expect(ClientShortcut.allCases.map(\.key) == ["N", "H", "↩", "D", "M", "G", "R", "+", "\u{2212}", "0"])
            #expect(ClientShortcut.disconnect.combination == "⌃⌥⇧ D")
            #expect(ClientShortcut.largerScale.combination == "⌃⌥⇧ +")
        #else
            #expect(
                ClientShortcut.allCases.map(\.key)
                    == ["N", "H", "Enter", "D", "M", "G", "R", "+", "\u{2212}", "0"])
            #expect(ClientShortcut.disconnect.combination == "Ctrl+Alt+Shift+D")
            #expect(ClientShortcut.largerScale.combination == "Ctrl+Alt+Shift++")
        #endif
        // The modifiers the texts name (left Control, Option/Alt, Shift) are the ones the client gets.
        let config = FreeRDPClientConfig.SDLConfig(useLocalMouseScrollDirection: false)
        #expect(config.hotkeyModifiers == ["KMOD_LCTRL", "KMOD_LALT", "KMOD_LSHIFT"])
    }

    /// The switches store what the client options are read from (`SessionOptions(defaults:question:)`).
    @Test(.usesPreferences) func settingsStoreWhatTheSessionReads() throws {
        let (defaults, name) = try TestDefaults.make()
        defer { TestDefaults.remove(name) }
        for option in AppSettings.connectionOptions {
            defaults.set(false, forKey: try #require(option.defaultsKey))
        }
        let question = DisconnectQuestion(title: "", detail: "", disconnect: "", cancel: "")
        let options = SessionOptions(defaults: defaults, question: question)
        #expect(!options.keepConnection && !options.preventSleep && options.disconnectQuestion == nil)
        #if os(macOS)
            #expect(AppSettings.Option.automaticUpdates.defaultsKey == nil)  // Sparkle keeps its own
        #else
            #expect(AppSettings.Option.automaticUpdates.defaultsKey == NewVersionCheck.enabledKey)
        #endif
        let updates = AppSettings.Option.automaticUpdates
        #expect(updates.explanation(updatesAvailable: true) != updates.explanation(updatesAvailable: false))
    }

    @Test func aboutNamesTheAuthor() {
        #expect(AboutDistanto.authorLine.arguments == [.text(ProjectLinks.author)])
        #expect(AboutDistanto.version("1.0 (5)").key == "Version %@")
    }
}

extension AppCatalogTests {
    @Test func appCommandTextsAreTranslated() throws {
        let catalog = try Self.catalog()
        var texts = AppCommand.allCases.map(\.title)
        texts += [QuitQuestion.title, QuitQuestion.message, QuitQuestion.quit, QuitQuestion.cancel]
        texts += ClientShortcut.allCases.map(\.action) + [ClientShortcut.intro, ClientShortcut.others]
        for option in AppSettings.Option.allCases {
            texts += [
                option.title, option.explanation(updatesAvailable: true), option.explanation(updatesAvailable: false),
            ]
        }
        texts += [AppSettings.connectionSection, AppSettings.connectionFooter]
        texts += [
            AboutDistanto.version("1"), AboutDistanto.summary, AboutDistanto.authorLine, AboutDistanto.license,
            AboutDistanto.sourceCode, AboutDistanto.supportAuthor, AboutDistanto.componentLicenses,
            AboutDistanto.licensesMissing, AboutDistanto.close,
        ]
        for text in texts {
            for language in ["cs", "sk"] {
                let translated = catalog.string(text, language: language)
                #expect(translated != catalog.string(text, language: "en"), "\(language): \(text.key)")
                #expect(
                    translated.range(of: "%(@|lld)", options: .regularExpression) == nil, "\(language): \(text.key)")
            }
        }
    }
}

extension AppCatalogTests {
    /// Every shared text is translated, also the variants of the platform these tests do not run on
    /// (`#if os(macOS)` in the `*+Texts.swift` files): a translation the same as English is a
    /// forgotten one, and a translation has the placeholders of its key only.
    @Test func everySharedTextIsTranslatedOnEveryPlatform() throws {
        let data = try Data(contentsOf: Self.url)
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        // The same in every language: names and examples.
        let unchanged: Set = ["NLA", "OK", "PIN", "TLS", "rdg.example.com"]
        // The kinds only: a translation may take them by position (`%2$@`), a plural form may leave one out.
        func placeholders(_ text: String) -> Set<String> {
            Set(text.matches(of: /%(?:\d+\$)?(@|lld|d)/).map { String($0.output.1) })
        }
        var checked = 0
        for (key, entry) in strings
        where entry["extractionState"] as? String == "manual" && entry["shouldTranslate"] as? Bool != false {
            let localizations = entry["localizations"] as? [String: [String: Any]] ?? [:]
            for language in ["cs", "sk"] {
                let values = Self.values(of: localizations[language] ?? [:])
                #expect(!values.isEmpty, "\(language): \(key)")
                for value in values {
                    #expect(value != key || unchanged.contains(key), "\(language): \(key)")
                    #expect(placeholders(value).isSubset(of: placeholders(key)), "\(language): \(key)")
                }
            }
            checked += 1
        }
        #expect(checked > 250)
    }

    /// The translated strings of one language: the string or every plural form.
    private static func values(of localization: [String: Any]) -> [String] {
        if let unit = localization["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
            return [value]
        }
        let plural = (localization["variations"] as? [String: Any])?["plural"] as? [String: [String: Any]]
        return plural?.values.compactMap { ($0["stringUnit"] as? [String: Any])?["value"] as? String } ?? []
    }
}
