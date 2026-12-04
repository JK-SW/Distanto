import Foundation
import Testing

@testable import DistantoKit

struct WelcomeTextsTests {
    static let utc = TimeZone(secondsFromGMT: 0) ?? .current
    static let certificate = CardCertificate(
        tokenID: "t", holderName: "Jan Novák", sha1: "aa", extendedKeyUsages: [],
        notAfter: Date(timeIntervalSince1970: 1_800_000_000))

    @Test func readyCardShowsTheHolderAndTheDayInTheLanguageOfTheTexts() {
        let step = Welcome.CardStep(
            .ready(Self.certificate, expiresInDays: nil), locale: .texts(in: "cs", region: .unitedStates),
            timeZone: Self.utc)
        #expect(step.title.key == "Card ready: %@" && step.title.arguments == [.text("Jan Novák")])
        #expect(step.detail?.arguments == [.text("15. ledna 2027")] && !step.detailIsWarning)
        #expect(step.advice == nil)
    }

    /// While the card is checked: its holder, with a spinner (the step's tone), not a bare number.
    @Test func checkedCardShowsTheHolder() {
        let readiness = CardReadiness.checking(Self.certificate, expiresInDays: nil)
        let step = Welcome.CardStep(readiness, locale: .texts(in: "en"), timeZone: Self.utc)
        #expect(step.title.key == "Checking the card: %@" && step.title.arguments == [.text("Jan Novák")])
        #expect(step.detail == nil && step.advice == nil)
        #expect(readiness.stepTone == .info && readiness.tone == .neutral)
        #expect(CardReadiness.noCard.stepTone == CardReadiness.noCard.tone)
    }

    @Test func expiringCertificateWarns() {
        let readiness = CardReadiness.ready(Self.certificate, expiresInDays: 3)
        let step = Welcome.CardStep(readiness, locale: .texts(in: "en"), timeZone: Self.utc)
        #expect(step.detail == readiness.title && step.detailIsWarning && step.advice == readiness.advice)
    }

    @Test func readyCardWithoutAnEndDateShowsOnlyTheHolder() {
        let certificate = CardCertificate(tokenID: "t", holderName: "Jan", sha1: "aa", extendedKeyUsages: [])
        let step = Welcome.CardStep(.ready(certificate, expiresInDays: nil), locale: .texts(in: "en"))
        #expect(step.detail == nil && !step.detailIsWarning && step.advice == nil)
    }

    @Test func renewedCertificateOnTheCardIsAdvised() {
        let readiness = CardReadiness.ready(Self.certificate, expiresInDays: 3, renewedOnCard: true)
        let step = Welcome.CardStep(readiness, locale: .texts(in: "en"), timeZone: Self.utc)
        #expect(step.detail == readiness.title && step.detailIsWarning)
        #expect(step.advice?.key.hasPrefix("A renewed certificate is on the card") == true)
    }

    /// Missing or not reading the card, the software to install is named by no maker (any card).
    @Test func missingOrUnknowingSoftwareIsToBeInstalled() {
        for readiness in [CardReadiness.noMiddleware, .unreadableCard] {
            let step = Welcome.CardStep(readiness, locale: .texts(in: "en"))
            #expect(step.title == readiness.title && step.detail == nil && step.advice == readiness.advice)
            #expect(step.advice?.key.lowercased().contains("install the software for") == true)
        }
        let reinsert = Welcome.CardStep(.needsReinsert, locale: .texts(in: "en"))
        #expect(reinsert.advice == CardReadiness.needsReinsert.advice)
    }

    @Test func approvalNamesTheModuleFile() {
        for reason in ModuleProblem.ApprovalReason.allCases {
            let message = ModuleProblem.Approval.message(path: "/Library/Card/libcard.dylib", reason: reason)
            #expect(message.arguments == [.text("libcard.dylib")], "\(reason)")
        }
    }
}

extension AppCatalogTests {
    @Test func alertAndWelcomeTextsAreTranslated() throws {
        let catalog = try Self.catalog()
        let alerts: [AppAlert] = [
            .profilesNotReadable, .profilesUnreadable(backup: "~/b"),
            .profilesPartlyUnreadable(skipped: 2, backup: "~/b"),
            .profilesFromNewerVersion, .profilesNotSaved, .rdpUnreadable, .rdpDuringConnection, .rdpWhileEditing,
            .noMiddleware, .clientMissing,
            .clientSettingsNotSaved, .modulePathUnusable, .gatewayMissing, .nlaUnavailable,
        ]
        var texts = alerts.flatMap { [$0.title, $0.message] }
        // The button that closes them (Linux; the macOS alerts have the system's): the same in every language.
        for language in ["cs", "sk"] { #expect(catalog.string(AppAlert.dismiss, language: language) == "OK") }
        let problems: [ModuleProblem] = [
            .configuredMissing(path: "/m"), .needsApproval(path: "/m", sha256: "aa"), .invalidSignature(path: "/m"),
            .unreadable(path: "/m"),
        ]
        texts += problems.flatMap { [$0.title, $0.message] }
        texts += [ModuleProblem.Approval.action, ModuleProblem.Approval.confirm, ModuleProblem.Approval.cancel]
        for reason in ModuleProblem.ApprovalReason.allCases {
            texts += [
                ModuleProblem.Approval.question(reason), ModuleProblem.Approval.message(path: "/m", reason: reason),
            ]
        }
        texts += [CardReadiness.tileTitle, CardReadiness.checking]
        texts += [Welcome.title, Welcome.subtitle, Welcome.setUpStep, Welcome.setUpStepDetail, Welcome.setUp]
        let step = Welcome.CardStep(.ready(WelcomeTextsTests.certificate, expiresInDays: nil), locale: .texts(in: "en"))
        texts += [step.title] + [step.detail].compactMap { $0 }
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
