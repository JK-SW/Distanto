import Testing

@testable import DistantoKit

@MainActor
struct CardFirstAnswerTests {
    final class FakeSystem {
        var certificates: [CardCertificate] = []
        var hasAnswered = false
        var report: (@MainActor @Sendable (CardEvent) -> Void)?
    }

    let system = FakeSystem()

    private func monitor() -> CardMonitor {
        let system = system
        var platform = CardPlatform(
            readCertificates: { system.certificates },
            watch: { report in
                system.report = report
                return nil
            },
            checkExecutable: nil, logger: .none)
        platform.awaitsCertificates = { !system.hasAnswered }
        return CardMonitor(platform: platform)
    }

    /// Also a token no reader reports: it is not missing until the system said so.
    @Test func readsTheCardUntilTheSystemAnswers() {
        let monitor = monitor()
        #expect(monitor.isReadingCard)
        system.report?(.cardInSomeReader(false))
        #expect(monitor.isReadingCard)
        system.hasAnswered = true
        system.certificates = [CardMonitorTests.certificate]
        system.report?(.tokensChanged)
        #expect(!monitor.isReadingCard && monitor.certificates.count == 1)
        // Later changes are not a start: the card was taken out.
        system.certificates = []
        system.report?(.tokensChanged)
        #expect(!monitor.isReadingCard)
    }

    @Test func thereIsNoCardWhenTheSystemListsNone() {
        let monitor = monitor()
        system.hasAnswered = true
        system.report?(.tokensChanged)
        #expect(!monitor.isReadingCard && monitor.certificates.isEmpty)
    }
}
