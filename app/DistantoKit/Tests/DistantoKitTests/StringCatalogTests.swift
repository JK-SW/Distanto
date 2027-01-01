import Foundation
import Testing

@testable import DistantoKit

struct LocalizedTextTests {
    @Test func keysAreMadeAsSwiftUIMakesThem() {
        let days = 3
        let name = "Jan Novák"
        let plain: LocalizedText = "Card ready"
        let number: LocalizedText = "Expires in \(days) days"
        let text: LocalizedText = "Card ready: \(name)"
        let percent: LocalizedText = "\(days) of 100% done"
        #expect(plain == LocalizedText(key: "Card ready"))
        #expect(number == LocalizedText(key: "Expires in %lld days", arguments: [.number(3)]))
        #expect(text == LocalizedText(key: "Card ready: %@", arguments: [.text("Jan Novák")]))
        #expect(percent.key == "%lld of 100%% done")
    }

    @Test func fillsPlaceholders() {
        let text = LocalizedText(key: "", arguments: [.text("A"), .number(2)])
        #expect(text.filling("%@ has %lld") == "A has 2")
        #expect(text.filling("%2$lld: %1$@") == "2: A")
        #expect(text.filling("100%% %@") == "100% A")
        #expect(text.filling("%@ %@ %@") == "A 2 %@")  // a missing argument stays visible
        #expect(text.filling("50% off") == "50% off")  // not a placeholder
    }
}

struct StringCatalogTests {
    static func sample() throws -> StringCatalog {
        try StringCatalog(
            json: """
                {"sourceLanguage": "en", "strings": {
                  "Card ready": {"localizations": {
                    "cs": {"stringUnit": {"state": "translated", "value": "Karta připravena"}}}},
                  "Expires in %lld days": {"localizations": {
                    "cs": {"variations": {"plural": {
                      "one": {"stringUnit": {"state": "translated", "value": "Vyprší za %lld den"}},
                      "few": {"stringUnit": {"state": "translated", "value": "Vyprší za %lld dny"}},
                      "many": {"stringUnit": {"state": "translated", "value": "Vyprší za %lld dne"}},
                      "other": {"stringUnit": {"state": "translated", "value": "Vyprší za %lld dní"}}}}},
                    "en": {"variations": {"plural": {
                      "one": {"stringUnit": {"state": "translated", "value": "Expires in %lld day"}},
                      "other": {"stringUnit": {"state": "translated", "value": "Expires in %lld days"}}}}}}},
                  "Only English": {},
                  "Unfinished": {"localizations": {
                    "cs": {"stringUnit": {"state": "new", "value": "Rozpracováno"}},
                    "sk": {"stringUnit": {"state": "translated", "value": ""}}}}
                }}
                """)
    }

    @Test func translatesAndFallsBackToEnglish() throws {
        #expect(try Self.sample().string("Card ready", language: "cs") == "Karta připravena")
        #expect(try Self.sample().string("Card ready", language: "en") == "Card ready")
        #expect(try Self.sample().string("Only English", language: "cs") == "Only English")
        #expect(try Self.sample().string("Not in the catalog", language: "cs") == "Not in the catalog")
        // As Xcode compiles it for macOS: only finished, non-empty translations.
        #expect(try Self.sample().string("Unfinished", language: "cs") == "Unfinished")
        #expect(try Self.sample().string("Unfinished", language: "sk") == "Unfinished")
    }

    @Test(arguments: [
        (1, "Vyprší za 1 den"), (2, "Vyprší za 2 dny"), (4, "Vyprší za 4 dny"), (5, "Vyprší za 5 dní"),
        (0, "Vyprší za 0 dní"), (22, "Vyprší za 22 dní"),
    ])
    func czechPlurals(days: Int, expected: String) throws {
        #expect(try Self.sample().string("Expires in \(days) days", language: "cs") == expected)
    }

    @Test func englishPlurals() throws {
        #expect(try Self.sample().string("Expires in \(1) days", language: "en") == "Expires in 1 day")
        #expect(try Self.sample().string("Expires in \(3) days", language: "en") == "Expires in 3 days")
    }

    @Test func choosesTheAppLanguage() throws {
        let catalog = try Self.sample()
        #expect(catalog.language(preferring: ["cs_CZ.UTF-8"]) == "cs")
        #expect(catalog.language(preferring: ["de-DE", "cs-CZ"]) == "cs")
        #expect(catalog.language(preferring: ["de-DE"]) == "en")
        #expect(catalog.language(preferring: []) == "en")
    }
}

/// The app's own catalog: what the shared code says exists there, translated.
struct AppCatalogTests {
    static let url = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Distanto/Resources/Localizable.xcstrings")

    static func catalog() throws -> StringCatalog { try StringCatalog(contentsOf: url) }

    /// Every state of the card, with and without a certificate that expires soon.
    static var cardStates: [CardReadiness] {
        let certificate = CardCertificate(tokenID: "t", holderName: "Jan Novák", sha1: "aa", extendedKeyUsages: [])
        return [
            .moduleProblem(.needsApproval(path: "/m", sha256: "aa")), .moduleProblem(.configuredMissing(path: "/m")),
            .moduleProblem(.invalidSignature(path: "/m")), .moduleProblem(.unreadable(path: "/m")), .noMiddleware,
            .needsReinsert, .ready(certificate, expiresInDays: nil), .ready(certificate, expiresInDays: 0),
            .ready(certificate, expiresInDays: 3), .ready(certificate, expiresInDays: 3, renewedOnCard: true),
            .expired, .reading, .unreadableCard, .noCard, .noSignInCertificate,
        ]
    }

    @Test func cardTextsAreTranslated() throws {
        let catalog = try Self.catalog()
        for state in Self.cardStates {
            for text in [state.summary, state.title, state.expiryShort, state.advice].compactMap({ $0 }) {
                for language in ["cs", "sk"] {
                    let translated = catalog.string(text, language: language)
                    #expect(translated != catalog.string(text, language: "en"), "\(language): \(text.key)")
                    #expect(!translated.contains("%"), "\(language): \(text.key)")
                }
            }
        }
    }

    @Test func czechCardTexts() throws {
        let catalog = try Self.catalog()
        let ready = Self.cardStates[7...8]
        #expect(catalog.string(CardReadiness.noCard.summary, language: "cs") == "Žádná karta")
        #expect(
            ready.map { catalog.string($0.title, language: "cs") } == [
                catalog.string("The sign-in certificate expires today.", language: "cs"),
                "Platnost přihlašovacího certifikátu končí za 3 dny.",
            ])
    }

    static let failures: [SessionFailure] = [
        .noCertificate, .wrongPIN, .cardLocked, .cardRefusedLogin, .pinNotOffered, .gatewayUnreachable, .gatewayDenied,
        .untrustedCertificate, .gatewayCertificateNotPublic, .multipleCertificates, .gatewayCertificateChanged,
        .unsupportedCardKey, .pinTimedOut, .cardTakenOut, .computerUnreachable, .securityRefused,
        .computerOffersOnlyWeakerSecurity,
        .computerCertificateChanged, .notAllowedOnComputer, .kerberosFailed, .clockSkew, .domainUnreachable,
        .computerUnknownToDomain, .accountUnknownToDomain, .accountRevoked, .domainNotTrusted,
        .cardCertificateRejected, .accountDisabled, .accountLockedOut, .accountExpired, .accountRestricted,
        .computerNotAllowedByGateway, .gatewayTemporarilyUnavailable, .gatewayNoSmartCard, .computerRefused,
        .noLicense, .windowsFailed, .connectionLost, .sessionTakenOver, .idleTimeout, .disconnectedByServer,
        .clientCrashed(signal: SIGKILL), .clientCrashed(signal: SIGSEGV), .other("ERRCONNECT_EXAMPLE"),
    ]

    /// Does not compile when `SessionFailure` gets a new case: add it here and to `failures`.
    @Test(arguments: failures) func failuresListsEveryCase(failure: SessionFailure) {
        switch failure {
        case .noCertificate, .wrongPIN, .cardLocked, .cardRefusedLogin, .pinNotOffered, .gatewayUnreachable,
            .gatewayDenied, .untrustedCertificate, .gatewayCertificateNotPublic, .multipleCertificates,
            .gatewayCertificateChanged, .unsupportedCardKey, .pinTimedOut, .cardTakenOut, .computerUnreachable,
            .securityRefused, .computerOffersOnlyWeakerSecurity, .computerCertificateChanged, .notAllowedOnComputer,
            .kerberosFailed, .clockSkew, .domainUnreachable, .computerUnknownToDomain, .accountUnknownToDomain,
            .accountRevoked, .domainNotTrusted, .cardCertificateRejected, .accountDisabled, .accountLockedOut,
            .accountExpired, .accountRestricted, .computerNotAllowedByGateway, .gatewayTemporarilyUnavailable,
            .gatewayNoSmartCard, .computerRefused, .noLicense, .windowsFailed, .connectionLost, .sessionTakenOver,
            .idleTimeout, .disconnectedByServer, .clientCrashed, .other:
            #expect(Self.failures.contains(failure))
        }
    }

    /// Each flag on its own, so every branch of the advice is reached.
    static var contexts: [FailureContext] {
        var contexts = [FailureContext()]
        let flags: [WritableKeyPath<FailureContext, Bool>] = [
            \.computerMayRequireStrongerSecurity, \.requiresFailedNLA, \.requiresNLAWithoutAnchor,
            \.securityWeakened, \.connectsWithoutNLANextTime,
        ]
        for flag in flags {
            var context = FailureContext()
            context[keyPath: flag] = true
            contexts.append(context)
        }
        for method in [SecurityMethod.nla, .tls] {
            var context = FailureContext()
            context.computerRequires = method
            contexts.append(context)
        }
        var trust = FailureContext()
        trust.trustableFingerprint = "ab:cd"
        contexts.append(trust)
        return contexts
    }

    @Test func failureTextsAreTranslated() throws {
        let catalog = try Self.catalog()
        for failure in Self.failures {
            for context in Self.contexts {
                let texts = [failure.title, failure.advice(context), failure.action(context)?.title].compactMap { $0 }
                for text in texts {
                    for language in ["cs", "sk"] {
                        let translated = catalog.string(text, language: language)
                        #expect(translated != catalog.string(text, language: "en"), "\(language): \(text.key)")
                        #expect(!translated.contains("%"), "\(language): \(text.key)")
                    }
                }
            }
        }
    }

    @Test func failureActions() {
        var trust = FailureContext()
        trust.trustableFingerprint = "ab:cd"
        var weaker = FailureContext()
        weaker.securityWeakened = true
        var nla = FailureContext()
        nla.requiresFailedNLA = true
        #expect(SessionFailure.computerCertificateChanged.action(trust) == .trustNewComputerCertificate)
        #expect(SessionFailure.computerCertificateChanged.action(FailureContext()) == nil)
        #expect(SessionFailure.computerOffersOnlyWeakerSecurity.action(weaker) == .connectWithWeakerSecurity)
        #expect(SessionFailure.securityRefused.action(nla) == .tryNLAAgain)
        #expect(SessionFailure.wrongPIN.action(trust) == nil)
    }

    /// Only what `StringCatalog` reads: plain translations and plurals by one number.
    @Test func catalogUsesOnlyWhatLinuxReads() throws {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.url)) as? [String: Any]
        let strings = try #require(json?["strings"] as? [String: [String: Any]])
        for (key, entry) in strings {
            for (language, value) in entry["localizations"] as? [String: [String: Any]] ?? [:] {
                let variations = value["variations"] as? [String: Any]
                #expect(variations.map { Set($0.keys) == ["plural"] } ?? true, "\(language): \(key)")
                #expect(value["substitutions"] == nil, "\(language): \(key)")
            }
        }
    }
}

#if os(macOS)
    /// Linux reads the catalog itself; macOS uses what Xcode compiles from it. Both must give the
    /// same text for every key, language and number.
    struct CompiledCatalogParityTests {
        @Test func sameAsTheCompiledCatalog() throws {
            let directory = FileManager.default.temporaryDirectory.appending(path: "distanto-l10n-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let compile = Process()
            compile.executableURL = URL(filePath: "/usr/bin/xcrun")
            compile.arguments = [
                "xcstringstool", "compile", AppCatalogTests.url.path, "--output-directory", directory.path,
            ]
            compile.standardOutput = FileHandle.nullDevice
            try compile.run()
            compile.waitUntilExit()
            try #require(compile.terminationStatus == 0)

            let catalog = try AppCatalogTests.catalog()
            for language in ["cs", "sk", "en"] {
                let bundle = try #require(Bundle(url: directory.appending(path: "\(language).lproj")))
                for key in catalog.strings.keys {
                    for number in [0, 1, 2, 3, 5, 21, 22] {
                        let text = Self.sample(key, number: number)
                        let compiled = text.translated(bundle: bundle, language: language)
                        #expect(catalog.string(text, language: language) == compiled, "\(language) \(number): \(key)")
                    }
                }
            }
        }

        /// The key with arguments for its placeholders: numbers get `number`, texts a word.
        static func sample(_ key: String, number: Int) -> LocalizedText {
            let pattern = /%(?:(\d+)\$)?(lld|ld|d|@)/
            var arguments: [Int: LocalizedText.Argument] = [:]
            var next = 0
            for match in key.replacingOccurrences(of: "%%", with: "").matches(of: pattern) {
                let index = match.1.flatMap { Int($0) }.map { $0 - 1 } ?? next
                next = index + 1
                // A text inside the text (translated first) with odd numbers, a plain word otherwise.
                let text: LocalizedText.Argument = number.isMultiple(of: 2) ? .text("Jan") : .localized("Connected")
                arguments[index] = match.2 == "@" ? text : .number(number)
            }
            return LocalizedText(
                key: key,
                arguments: (0..<(arguments.keys.max().map { $0 + 1 } ?? 0)).map {
                    arguments[$0] ?? .text("")
                })
        }
    }
#endif

extension StringCatalog {
    init(json: String) throws {
        try self.init(data: Data(json.utf8))
    }
}
