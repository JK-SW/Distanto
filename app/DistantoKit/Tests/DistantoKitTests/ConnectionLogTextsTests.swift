import Foundation
import Testing

@testable import DistantoKit

struct NestedTextTests {
    @Test func aTextInsideATextIsTranslatedFirst() throws {
        let catalog = try AppCatalogTests.catalog()
        let failed = ConnectionLogEvent.reconnectFailed(.wrongPIN).message(locale: .texts(in: "cs"))
        let text = try #require(failed)
        #expect(text.key == "A reconnection attempt failed: %@")
        #expect(text.arguments == [.localized(SessionFailure.wrongPIN.title)])
        let czech = catalog.string(text, language: "cs")
        #expect(czech.hasSuffix(catalog.string(SessionFailure.wrongPIN.title, language: "cs")))
        #expect(!czech.contains("%") && czech != catalog.string(text, language: "en"))
        #expect(text.filling("%@") == SessionFailure.wrongPIN.title.key, "unresolved: the key, not a crash")
    }
}

extension AppCatalogTests {
    static var logEvents: [ConnectionLogEvent] {
        [
            .connecting, .signingInToGateway, .gatewayAccepted, .security(.nla), .security(.tls), .security(.rdp),
            .desktopShown, .signedIn, .changedCertificateTrusted, .renewedCertificateVerified, .connectionInterrupted,
            .gatewaySessionExpired, .soundFailed, .connectedWithoutSound, .reconnecting(attempt: 2, total: 10),
            .reconnected,
            .reconnectFailed(.connectionLost), .cardInUse, .cardRemoved, .cardInserted, .scaleChanged(150),
            .scaleChanged(nil),
            .ended(.closedByUser), .ended(.failed(.other("ERRCONNECT_EXAMPLE"))), .ended(.failed(.wrongPIN)),
        ]
    }

    @Test func logTextsAreTranslated() throws {
        let catalog = try Self.catalog()
        let window: [LocalizedText] = [
            LogWindow.title, LogWindow.noConnection, LogWindow.noConnectionDetail, LogWindow.nothingWritten,
            LogWindow.nothingWrittenDetail, LogWindow.show, LogWindow.important, LogWindow.details, LogWindow.showHelp,
            LogWindow.copy, LogWindow.copyHelp, LogWindow.save, LogWindow.saveHelp,
        ]
        let severities = [ConnectionLogEvent.Severity.info, .warning, .error].map(\.label)
        let messages = Self.logEvents.compactMap { $0.message(locale: .texts(in: "en")) }
        #expect(messages.count == Self.logEvents.count)
        for text in window + severities + messages {
            for language in ["cs", "sk"] {
                let translated = catalog.string(text, language: language)
                #expect(translated != catalog.string(text, language: "en"), "\(language): \(text.key)")
                #expect(
                    translated.range(of: "%(@|lld)", options: .regularExpression) == nil, "\(language): \(text.key)")
            }
        }
        #expect(ConnectionLogEvent.unknown("x", isError: false).message(locale: .texts(in: "en")) == nil)
    }
}
