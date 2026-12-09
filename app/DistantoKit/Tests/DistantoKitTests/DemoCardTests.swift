import Foundation
import Testing

@testable import DistantoKit

/// The demo card's states (screenshots of states no real card has at hand).
@MainActor
struct DemoCardTests {
    /// An expiring card expires in 10 days at any time of the day, also late in the evening.
    @Test(arguments: [0, 1, 12, 23]) func expiresInTenDaysAtAnyHour(hour: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Prague"))
        let date = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: hour, minute: 30)))
        let expiry = DemoCard.noon(inDays: 10, from: date, calendar: calendar)
        let certificate = CardCertificate(
            tokenID: "demo", holderName: "Jan Novák", sha1: String(repeating: "0", count: 40),
            extendedKeyUsages: [CardCertificate.smartCardLogonOID], notBefore: date, notAfter: expiry)
        #expect(certificate.daysUntilExpiry(at: date, calendar: calendar) == 10)
    }

    @Test func readsTheEnvironment() {
        #expect(DemoCard(environment: [:]) == nil)
        #expect(DemoCard(environment: ["DISTANTO_DEMO_CARD": "Jan Novák"]) == DemoCard(holder: "Jan Novák"))
        #expect(
            DemoCard(environment: ["DISTANTO_DEMO_CARD": "Jan Novák", "DISTANTO_DEMO_CARD_STATE": "expired"])
                == DemoCard(holder: "Jan Novák", state: .expired))
        #expect(
            DemoCard(environment: ["DISTANTO_DEMO_CARD": "Jan Novák", "DISTANTO_DEMO_CARD_STATE": "nonsense"])?.state
                == .ready)
    }

    /// Each state reads as its card readiness, as the app works it out (with card software).
    @Test(arguments: DemoCard.State.allCases.filter { $0 != .noMiddleware })
    func stateReadsAsItsReadiness(_ state: DemoCard.State) {
        let monitor = CardMonitor(
            platform: CardPlatform(
                readCertificates: { [] }, watch: { _ in nil }, checkExecutable: nil, logger: .none,
                demoCard: DemoCard(holder: "Jan Novák", state: state)))
        monitor.module = "/usr/lib/pkcs11.so"  // as the app sets it: the demo stays as it is
        let date = Date()
        let readiness = CardReadiness.evaluate(
            moduleProblem: nil, hasMiddleware: true,
            cards: InsertedCards(
                certificates: monitor.certificates, isReading: monitor.isReadingCard,
                needsReinsert: monitor.pkcs11State == .noToken && !monitor.certificates.isEmpty,
                isUnreadable: monitor.foundNothingOnCard),
            signInCertificate: monitor.signInCertificate(preferredSHA1: nil), at: date)
        switch state {
        case .ready: #expect(readiness == .ready(monitor.certificates[0], expiresInDays: nil))
        case .expiring: #expect(readiness == .ready(monitor.certificates[0], expiresInDays: 10))
        case .expired: #expect(readiness == .expired)
        case .noCertificate: #expect(readiness == .noSignInCertificate)
        case .reinsert: #expect(readiness == .needsReinsert)
        case .reading: #expect(readiness == .reading)
        case .noCard: #expect(readiness == .noCard)
        case .unreadable: #expect(readiness == .unreadableCard)
        case .noMiddleware: Issue.record("not a state of the card")
        }
    }
}

extension AppModelTests {
    /// Without card software although some is installed: no module, no problem with one.
    @Test(.usesPreferences) func demoCardWithoutCardSoftware() {
        defer { cleanUp() }
        let module = PKCS11ModuleLocator.Middleware(name: "ProID+", modulePath: "/usr/lib/pkcs11.so")
        let model = model(demoCard: DemoCard(holder: "Jan Novák", state: .noMiddleware), modules: [module])
        #expect(model.middleware == nil && model.moduleProblem == nil && model.cards.module == nil)
        #expect(model.cardReadiness == .noMiddleware)
    }

    /// The app works out a card its software cannot read (`AppModel.cardUnreadable`; how it reads:
    /// `stateReadsAsItsReadiness`).
    @Test(.usesPreferences) func demoCardTheSoftwareCannotRead() {
        defer { cleanUp() }
        let module = PKCS11ModuleLocator.Middleware(name: "OpenSC", modulePath: "/usr/lib/pkcs11.so")
        #expect(model(demoCard: DemoCard(holder: "Jan Novák", state: .unreadable), modules: [module]).cardUnreadable)
        #expect(!model(demoCard: DemoCard(holder: "Jan Novák", state: .noCard), modules: [module]).cardUnreadable)
    }
}
