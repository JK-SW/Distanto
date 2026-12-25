import DistantoKit
import Foundation
import Testing

struct CardReadinessTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400

    func cert(_ sha: Character, expiresIn days: Double) -> CardCertificate {
        CardCertificate(
            tokenID: "t", holderName: "Holder", sha1: String(repeating: sha, count: 40),
            extendedKeyUsages: [CardCertificate.smartCardLogonOID],
            notBefore: now.addingTimeInterval(-400 * day), notAfter: now.addingTimeInterval(days * day))
    }

    func evaluate(
        moduleProblem: ModuleProblem? = nil, hasMiddleware: Bool = true, needsReinsert: Bool = false,
        signIn: CardCertificate? = nil, certificates: [CardCertificate] = [], isReading: Bool = false,
        isChecking: Bool = false, isUnreadable: Bool = false, isKnown: Bool = false
    ) -> CardReadiness {
        CardReadiness.evaluate(
            moduleProblem: moduleProblem, hasMiddleware: hasMiddleware,
            cards: InsertedCards(
                certificates: certificates, isReading: isReading, needsReinsert: needsReinsert, isChecking: isChecking,
                isUnreadable: isUnreadable, isKnown: isKnown),
            signInCertificate: signIn, at: now)
    }

    /// The certificates macOS lists at once are shown while the card software checks the card, but
    /// the card reads ready only once it is checked; problems still come first.
    @Test func checkedBeforeReady() {
        let valid = cert("a", expiresIn: 300)
        let checking = evaluate(signIn: valid, certificates: [valid], isChecking: true)
        #expect(checking == .checking(valid, expiresInDays: nil) && checking.certificate == valid)
        #expect(checking.tone == .neutral && !checking.needsNotice)
        #expect(checking.summary == CardReadiness.checking)
        #expect(evaluate(needsReinsert: true, signIn: valid, certificates: [valid], isChecking: true) == .needsReinsert)
        #expect(evaluate(isChecking: true) == .noCard)
        // A certificate that expires soon is warned about meanwhile too, still "checking".
        let soon = cert("b", expiresIn: 5)
        let checkingSoon = evaluate(signIn: soon, certificates: [soon], isChecking: true)
        #expect(checkingSoon == .checking(soon, expiresInDays: 5) && checkingSoon.tone == .warning)
        #expect(
            checkingSoon.needsNotice
                && checkingSoon.expiryShort == CardReadiness.ready(soon, expiresInDays: 5).expiryShort)
        #expect(checkingSoon.title == CardReadiness.ready(soon, expiresInDays: 5).title)
        #expect(evaluate(signIn: valid, certificates: [valid]).certificate == valid)
        #expect(CardReadiness.noCard.certificate == nil)
    }

    @Test func aModuleProblemComesFirst() {
        let valid = cert("a", expiresIn: 300)
        let problem = ModuleProblem.needsApproval(path: "/m.dylib", sha256: "00")
        #expect(
            evaluate(moduleProblem: problem, hasMiddleware: false, signIn: valid, certificates: [valid])
                == .moduleProblem(problem))
    }

    @Test func missingSoftwareThenReinsertBeforeTheCertificate() {
        let valid = cert("a", expiresIn: 300)
        #expect(evaluate(hasMiddleware: false, needsReinsert: true, signIn: valid) == .noMiddleware)
        #expect(evaluate(needsReinsert: true, signIn: valid, certificates: [valid]) == .needsReinsert)
    }

    @Test func readyWithAnExpiryWarning() {
        let valid = cert("a", expiresIn: 300)
        #expect(evaluate(signIn: valid, certificates: [valid]) == .ready(valid, expiresInDays: nil))
        let soon = cert("b", expiresIn: 5)
        let days = soon.expiryWarning(at: now)
        #expect(days != nil)
        #expect(evaluate(signIn: soon, certificates: [soon]) == .ready(soon, expiresInDays: days))
    }

    /// A connection set to an older certificate is warned about that one, not the renewed one.
    @Test func theWarningConcernsTheCertificateUsed() {
        let old = cert("a", expiresIn: 3)
        let renewed = cert("b", expiresIn: 300)
        guard
            case .ready(let certificate, let days?, let renewedOnCard) = evaluate(
                signIn: old, certificates: [old, renewed])
        else {
            Issue.record("expected a warning")
            return
        }
        #expect(certificate == old)
        #expect(renewedOnCard)
        #expect(days == old.expiryWarning(at: now))
        #expect(evaluate(signIn: renewed, certificates: [old, renewed]) == .ready(renewed, expiresInDays: nil))
    }

    /// Only one certificate, expiring: IT has to renew it.
    @Test func nothingRenewedOnTheCard() {
        let soon = cert("a", expiresIn: 3)
        guard case .ready(_, .some, let renewedOnCard) = evaluate(signIn: soon, certificates: [soon]) else {
            Issue.record("expected a warning")
            return
        }
        #expect(!renewedOnCard)
    }

    @Test func withoutASignInCertificate() {
        #expect(evaluate(certificates: [cert("a", expiresIn: -3)]) == .expired)
        #expect(evaluate(isReading: true) == .reading)
        #expect(evaluate() == .noCard)
        let signature = CardCertificate(tokenID: "t", holderName: "x", sha1: "", extendedKeyUsages: [])
        #expect(evaluate(certificates: [signature]) == .noSignInCertificate)
    }

    /// A card in a reader its software finds nothing on: said after reading it, not while it is
    /// read; a card with certificates (none for signing in) is told as such; missing software first.
    @Test func aCardTheSoftwareCannotRead() {
        #expect(evaluate(isUnreadable: true) == .unreadableCard)
        #expect(evaluate(isReading: true, isUnreadable: true) == .reading)
        #expect(evaluate(isKnown: true) == .noSignInCertificate)
        let signature = CardCertificate(tokenID: "t", holderName: "x", sha1: "", extendedKeyUsages: [])
        #expect(evaluate(certificates: [signature], isUnreadable: true) == .noSignInCertificate)
        #expect(evaluate(hasMiddleware: false, isUnreadable: true) == .noMiddleware)
        #expect(CardReadiness.unreadableCard.tone == .warning && CardReadiness.unreadableCard.needsNotice)
    }

    @Test func tones() {
        #expect(CardReadiness.moduleProblem(.invalidSignature(path: "/m")).tone == .error)
        #expect(CardReadiness.moduleProblem(.unreadable(path: "/m")).tone == .error)
        #expect(CardReadiness.moduleProblem(.configuredMissing(path: "/m")).tone == .warning)
        #expect(CardReadiness.ready(cert("a", expiresIn: 300), expiresInDays: nil).tone == .success)
        #expect(CardReadiness.ready(cert("a", expiresIn: 3), expiresInDays: 3).tone == .warning)
        #expect(CardReadiness.reading.tone == .info)
        #expect(CardReadiness.noCard.tone == .neutral)
        #expect(CardReadiness.expired.tone == .warning)
    }
}
