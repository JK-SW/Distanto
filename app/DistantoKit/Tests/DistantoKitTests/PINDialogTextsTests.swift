import Testing

@testable import DistantoKit

struct PINDialogTextsTests {
    @Test func theMostUrgentNoticeWins() {
        var policy = PINPolicy.unknown
        #expect(policy.notice == .general)
        policy = PINPolicy(minLength: 6, maxLength: 8, flags: 0)
        #expect(policy.notice == .lengths(min: 6, max: 8))
        #expect(policy.notice.text.key == "The PIN has %lld–%lld characters. Several wrong attempts lock the card.")
        policy.countLow = true
        #expect(policy.notice == .fewAttempts && policy.notice.tone == .warning)
        policy.finalTry = true
        #expect(policy.notice == .finalTry && policy.notice.isEmphasized)
        policy.locked = true
        #expect(policy.notice == .locked && policy.notice.tone == .error && !policy.notice.isEmphasized)
    }

    @Test func namesTheHost() {
        #expect(PINDialog.signingIn(to: "pc01.example.com").arguments == [.text("pc01.example.com")])
    }
}

extension AppCatalogTests {
    /// The filled-in texts (translations themselves: `everySharedTextIsTranslatedOnEveryPlatform`).
    @Test func pinDialogTextsAreFilledIn() throws {
        let catalog = try Self.catalog()
        let notices: [PINPolicy.Notice] = [.locked, .finalTry, .fewAttempts, .lengths(min: 4, max: 8), .general]
        var texts = [PINDialog.title, PINDialog.signingIn(to: "pc01.example.com"), PINDialog.field]
        texts += [PINDialog.cancel, PINDialog.signIn] + notices.map(\.text)
        for text in texts {
            for language in ["en", "cs", "sk"] {
                let translated = catalog.string(text, language: language)
                #expect(
                    translated.range(of: "%(@|lld)", options: .regularExpression) == nil, "\(language): \(text.key)")
            }
        }
        let host = PINDialog.signingIn(to: "pc01.example.com")
        #expect(catalog.string(host, language: "cs") == "Přihlášení k pc01.example.com.")
    }
}
