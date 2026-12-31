import Foundation
import Testing

@testable import DistantoKit

struct SessionStatusTests {
    @Test func statusFollowsThePhase() {
        #expect(SessionStatus(phase: nil, stopping: false) == nil)
        #expect(SessionStatus(phase: .ended(.closedByUser), stopping: false) == nil)
        #expect(SessionStatus(phase: .waitingForPIN, stopping: false) == .steps(current: .cardPIN))
        #expect(SessionStatus(phase: .connectingComputer, stopping: false) == .steps(current: .connectComputer))
        #expect(SessionStatus(phase: .connected, stopping: false) == .connected)
        #expect(SessionStatus(phase: .reconnecting, stopping: false)?.tone == .info)
        #expect(SessionStatus(phase: .ended(.failed(.cardLocked)), stopping: false)?.tone == .error)
        #expect(SessionStatus(phase: .connected, stopping: true) == .stopping(hadDesktop: true))
        #expect(SessionStatus(phase: .starting, stopping: true)?.title?.key == "Cancelling…")
    }

    @Test func steps() {
        let states = ConnectionStep.allCases.map { $0.state(current: .gatewaySignIn) }
        #expect(states == [.done, .done, .inProgress, .waiting])
        #expect(ConnectionStep.cardPIN.hint != nil && ConnectionStep.startClient.hint == nil)
        #expect(ConnectionStep.State.waiting.accessibilityValue == nil)
    }

    @Test func button() {
        #expect(SessionButton(phase: .ended(.closedByUser), running: false) == .connect)
        #expect(SessionButton(phase: .waitingForPIN, running: true) == .cancel)
        #expect(SessionButton(phase: .reconnecting, running: true) == .disconnect)
    }

    /// No stale result during a session or next to the failure that says it already.
    @Test func gatewayStatusShown() {
        #expect(GatewayReachability.shown(.reachable, sessionRunning: false, phase: nil) == .reachable)
        #expect(GatewayReachability.shown(.reachable, sessionRunning: true, phase: .connected) == nil)
        let failed = SessionPhase.ended(.failed(.gatewayUnreachable))
        #expect(GatewayReachability.shown(.unreachable, sessionRunning: false, phase: failed) == nil)
        let lost = SessionPhase.ended(.failed(.connectionLost))
        #expect(GatewayReachability.shown(.unreachable, sessionRunning: false, phase: lost) == .unreachable)
    }

    @Test func summary() throws {
        var profile = ConnectionProfile(name: "x", computer: try HostAddress(parsing: "pc.corp.example"))
        let certificate = CardCertificate(
            tokenID: "t", holderName: "Jan Novák", sha1: "aa", extendedKeyUsages: [],
            notAfter: Date(timeIntervalSince1970: 1_800_000_000))
        let soon = ConnectionSummary(profile: profile, readiness: .ready(certificate, expiresInDays: 3), gateway: nil)
        #expect(soon.rows.map(\.kind) == [.card, .gateway, .certificate])
        #expect(soon.rows[0].value == .name("Jan Novák") && soon.rows[0].mark?.word == .ready)
        #expect(soon.rows[1].value == .notSet && soon.rows[1].value.isState && soon.rows[1].mark?.tone == .warning)
        #expect(soon.rows[2].mark?.word?.text == CardReadiness.ready(certificate, expiresInDays: 3).expiryShort)
        // In the language of the texts, in a fixed time zone (the day would differ west of UTC−8).
        let utc = try #require(TimeZone(identifier: "UTC"))
        let english = soon.rows[2].value.text(locale: .texts(in: "en", region: .unitedStates), timeZone: utc)
        #expect(english.arguments == [.text("January 15, 2027")])
        let czech = soon.rows[2].value.text(locale: .texts(in: "cs", region: .unitedStates), timeZone: utc)
        #expect(czech.arguments == [.text("15. ledna 2027")], "Czech with an American region")

        profile.gateway = try HostAddress(parsing: "rdg.example.com")
        let noCard = ConnectionSummary(profile: profile, readiness: .noCard, gateway: .reachable)
        #expect(noCard.rows.count == 2 && noCard.rows[0].value.isState && noCard.rows[0].mark == nil)
        #expect(noCard.rows[1].value == .name("rdg.example.com") && noCard.rows[1].mark?.word == .reachable)
        // Being checked: the holder and the certificate, "Checking…" instead of "Ready".
        let checking = ConnectionSummary(
            profile: profile, readiness: .checking(certificate, expiresInDays: nil), gateway: nil)
        #expect(checking.rows.map(\.kind) == [.card, .gateway, .certificate])
        #expect(checking.rows[0].value == .name("Jan Novák"))
        #expect(checking.rows[0].mark == .init(tone: .neutral, word: .checking))
        #expect(checking.rows[0].mark?.hasDot == false && soon.rows[0].mark?.hasDot == true)
        #expect(checking.rows[2].mark == nil)
        let expired = ConnectionSummary(profile: profile, readiness: .expired, gateway: .unreachable)
        #expect(expired.rows[0].mark == .init(tone: CardReadiness.expired.tone, word: nil))
        #expect(expired.rows[1].mark == .init(tone: .warning, word: .unreachable))
    }

    /// Every phase has its status (a new phase must be decided on: `SessionStatus.init` lists them all).
    @Test func connectingPhasesShowTheirStep() {
        let phases: [SessionPhase] = [.starting, .waitingForPIN, .authenticatingGateway, .connectingComputer]
        #expect(
            phases.map { SessionStatus(phase: $0, stopping: false) }
                == ConnectionStep.allCases.map { .steps(current: $0) })
    }
}

extension AppCatalogTests {
    @Test func connectionScreenTextsAreTranslated() throws {
        let catalog = try Self.catalog()
        let statuses: [SessionStatus] = [
            .stopping(hadDesktop: true), .stopping(hadDesktop: false), .connected, .reconnecting,
        ]
        var texts = statuses.compactMap(\.title) + [SessionStatus.reconnectingDetail]
        texts += ConnectionStep.allCases.flatMap { [$0.title, $0.hint] }.compactMap { $0 }
        texts += [ConnectionStep.State.done, .inProgress].compactMap(\.accessibilityValue)
        texts += [SessionButton.connect, .cancel, .disconnect].map(\.title)
        texts += [ConnectionNotice.missingGateway, .gatewayUnreachable, .cardInUse].flatMap { [$0.title, $0.message] }
            .compactMap {
                $0
            }
        texts += [DonationOffer.message, DonationOffer.support, DonationOffer.close]
        var profile = ConnectionProfile(name: "x", computer: try HostAddress(parsing: "pc.corp.example"))
        let certificate = CardCertificate(
            tokenID: "t", holderName: "Jan", sha1: "aa", extendedKeyUsages: [], notAfter: Date(timeIntervalSince1970: 0)
        )
        for readiness in [CardReadiness.ready(certificate, expiresInDays: 3), .noCard] {
            for gateway in [GatewayReachability.reachable, .unreachable] {
                for row in ConnectionSummary(profile: profile, readiness: readiness, gateway: gateway).rows {
                    let value = row.value.text(locale: .texts(in: "en"))
                    texts += [row.kind.label, value, row.mark?.word?.text].compactMap { $0 }.filter { $0.key != "%@" }
                }
            }
            profile.gateway = try HostAddress(parsing: "rdg.example.com")
        }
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

/// What the selected connection's page shows (both apps draw it).
struct ConnectionDetailContentTests {
    static func content(
        _ phase: SessionPhase?, running: Bool = false, stopping: Bool = false, isLastAttempt: Bool = true,
        gateway: GatewayReachability? = .reachable, readiness: CardReadiness = .noCard, donation: Bool = true,
        hasGateway: Bool = true
    ) throws -> ConnectionDetailContent {
        let profile = ConnectionProfile(
            name: "Office", computer: try HostAddress(parsing: "pc01.example.com"),
            gateway: hasGateway ? try HostAddress(parsing: "rdg.example.com") : nil)
        return ConnectionDetailContent(
            profile: profile, phase: phase, running: running, stopping: stopping, isLastAttempt: isLastAttempt,
            gateway: gateway, readiness: readiness, donationOffer: donation)
    }

    /// Idle: the overview and the notices that are due.
    @Test func idle() throws {
        let idle = try Self.content(nil, gateway: .unreachable)
        #expect(idle.showsOverview && idle.session == nil && !idle.missingGateway)
        #expect(idle.gatewayUnreachable && idle.card == .noCard && idle.donationOffer)
        #expect(try Self.content(nil, gateway: .reachable, readiness: .reading).card == nil)
        #expect(try Self.content(nil, hasGateway: false).missingGateway)
    }

    /// While connecting the steps take the overview's place; while a session runs, the gateway,
    /// the card and the offer wait.
    @Test func whileConnecting() throws {
        let connecting = try Self.content(.waitingForPIN, running: true, gateway: .unreachable)
        #expect(!connecting.showsOverview && connecting.session == .steps(current: .cardPIN))
        #expect(!connecting.gatewayUnreachable && connecting.card == nil && !connecting.donationOffer)
        let connected = try Self.content(.connected, running: true)
        #expect(connected.showsOverview && connected.session == .connected)
        #expect(try Self.content(.connected, running: true, stopping: true).session == .stopping(hadDesktop: true))
    }

    /// The card's notice says why no certificate was found, so the failure is not told beside it;
    /// a card that works or only expires soon does not explain it.
    @MainActor @Test func aCardProblemIsToldOnce() throws {
        let failed = SessionPhase.ended(.failed(.noCertificate))
        for readiness in [CardReadiness.needsReinsert, .unreadableCard, .noCard] {
            let shown = try Self.content(failed, readiness: readiness)
            #expect(shown.session == nil && shown.card == readiness)
        }
        let card = CardMonitorTests.certificate
        for readiness in [CardReadiness.ready(card, expiresInDays: nil), .ready(card, expiresInDays: 3), .reading] {
            #expect(try Self.content(failed, readiness: readiness).session == .failed(.noCertificate))
        }
        let other = try Self.content(.ended(.failed(.wrongPIN)), readiness: .needsReinsert)
        #expect(other.session == .failed(.wrongPIN) && other.card == .needsReinsert)
    }

    /// A failure belongs to the connection that failed: another one selected afterwards shows none.
    @Test func aFailureOnlyForItsConnection() throws {
        let failed = SessionPhase.ended(.failed(.wrongPIN))
        #expect(try Self.content(failed).session == .failed(.wrongPIN))
        let other = try Self.content(failed, isLastAttempt: false)
        #expect(other.session == nil && other.showsOverview && other.card == .noCard)
    }
}
