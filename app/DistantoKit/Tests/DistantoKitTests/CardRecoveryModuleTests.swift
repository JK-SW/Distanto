import Foundation
import Testing

@testable import DistantoKit

/// Certificates the system does not hand out, read through the module.
extension CardRecoveryTests {
    static func reading(_ holders: [String]) -> String {
        PKCS11CardReading(
            result: ready,
            certificates: holders.map { .init(der: Data($0.utf8), slot: 0, hasKey: true) }
        ).encoded
    }

    /// A card in a reader the system gives no certificates of.
    func withheld() throws -> CardMonitor {
        let monitor = try cards.monitor {
            $0.certificatesFromModule = CardMonitorTests.describe
            $0.canResetCards = true
        }
        monitor.module = Self.module
        try report(.reader("Reader 1", cardIn: true))
        try report(.cardInSomeReader(true))
        return monitor
    }

    @Test func certificatesTheSystemWithholdsAreReadThroughTheModule() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try cards.checkPrints(Self.reading(["Jan"]))
        #expect(monitor.isReadingCard && !monitor.isChecking)
        monitor.systemGaveNoCertificates()  // after a while
        #expect(monitor.isReadingCard && monitor.isChecking && !monitor.foundNothingOnCard)
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.map(\.holderName) == ["Jan"] && monitor.pkcs11State == .ready)
        #expect(!monitor.isReadingCard && checks == ["--check-card \(Self.module) --certificates"])

        // They stay while the system gives none, also after waking up (checked again).
        let report = try #require(cards.fake.report)
        report(.tokensChanged)
        #expect(monitor.certificates.count == 1 && !monitor.isChecking)
        report(.wokeUp)
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1 && checks.count == 2)

        // The system gives them again: its own are used.
        cards.fake.certificates = [CardMonitorTests.certificate]
        report(.tokensChanged)
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates == [CardMonitorTests.certificate])
        #expect(checks.last == "--check-card \(Self.module)")
    }

    @Test func certificatesReadThroughTheModuleGoWithTheCard() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try cards.checkPrints(Self.reading(["Jan"]))
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1)
        let report = try #require(cards.fake.report)
        report(.reader("Reader 1", cardIn: false))
        #expect(monitor.certificates.isEmpty && monitor.pkcs11State == nil)
        report(.cardInSomeReader(false))
        #expect(!monitor.isReadingCard && !monitor.foundNothingOnCard)
    }

    /// Mute and withheld at once: reset, then read.
    @Test func aMuteCardIsResetBeforeItIsRead() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try Self.reading(["Jan"]).write(to: cards.resetResult, atomically: true, encoding: .utf8)
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1 && resets == 1)

        // Mute for good after waking up: its certificates stay, it has to be inserted again.
        try cards.checkPrints(PKCS11ProbeResult(state: .noToken))
        try PKCS11ProbeResult(state: .noToken).encoded.write(
            to: cards.resetResult, atomically: true, encoding: .utf8)
        try report(.wokeUp)
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1 && monitor.pkcs11State == .noToken && !monitor.isReadingCard)
    }

    /// The software to install is the advice only for a card the module does not know.
    @Test func aCardTheModuleKnowsIsNotUnreadable() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try cards.checkPrints(Self.reading([]))
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        #expect(monitor.moduleSeesCard && !monitor.foundNothingOnCard && !monitor.isReadingCard)

        try cards.checkPrints(PKCS11ProbeResult(state: .noToken))
        try PKCS11ProbeResult(state: .noToken).encoded.write(
            to: cards.resetResult, atomically: true, encoding: .utf8)
        try report(.wokeUp)
        await cards.waitForCheck(monitor)
        #expect(!monitor.moduleSeesCard && monitor.foundNothingOnCard)
    }

    /// A mute card (`ReaderSlots`: in the reader, not usable) is no card taken out: its certificates
    /// stay and it is reset.
    @Test func aMuteCardReadThroughTheModuleStays() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try cards.checkPrints(Self.reading(["Jan"]))
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)

        try cards.checkPrints(PKCS11ProbeResult(state: .noToken))
        try Self.reading(["Jan"]).write(to: cards.resetResult, atomically: true, encoding: .utf8)
        try report(.cardInSomeReader(false))
        #expect(monitor.certificates.count == 1)
        try report(.wokeUp)
        try report(.cardInSomeReader(true))
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1 && monitor.pkcs11State == .ready && resets == 1)
    }

    /// Mute from the start: nothing is being read, but it is reset and read after a while.
    @Test func aCardMuteFromTheStartIsReset() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try Self.reading(["Jan"]).write(to: cards.resetResult, atomically: true, encoding: .utf8)
        try report(.cardInSomeReader(false))
        #expect(!monitor.isReadingCard)
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1 && resets == 1)
    }

    @Test func aSecondCardIsReadThroughTheModuleToo() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try cards.checkPrints(Self.reading([]))
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.isEmpty && monitor.moduleSeesCard)

        try cards.checkPrints(Self.reading(["Jan"]))
        try report(.reader("Reader 2", cardIn: true))
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.map(\.holderName) == ["Jan"])

        // One of them taken out: the other one is read again.
        try report(.reader("Reader 1", cardIn: false))
        #expect(monitor.certificates.isEmpty && monitor.isReadingCard)
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1)
    }

    /// The module was approved only after reading the card gave up.
    @Test func aModuleSetLaterReadsTheCard() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        monitor.module = nil
        monitor.systemGaveNoCertificates()
        #expect(!monitor.isReadingCard && !monitor.isChecking)
        try cards.checkPrints(Self.reading(["Jan"]))
        monitor.module = Self.module
        #expect(monitor.isReadingCard)
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1)
        // Without a module nothing says what is on the card.
        monitor.module = nil
        #expect(monitor.certificates.isEmpty)
    }

    @Test func aFailedReadIsTriedAgainAFewTimes() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try cards.checkPrints(PKCS11ProbeResult(state: .failed(code: PKCS11ProbeResult.crashedCode)))
        for attempt in 1...CardMonitor.maximumFailedReads {
            monitor.systemGaveNoCertificates()
            await cards.waitForCheck(monitor)
            let last = attempt == CardMonitor.maximumFailedReads
            #expect(monitor.isReadingCard == !last && monitor.needsReinsert == last)
        }
        #expect(resets == 0, "a crash says nothing about the card")
        // The system reports a change: read again.
        try cards.checkPrints(Self.reading(["Jan"]))
        try report(.tokensChanged)
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1 && !monitor.needsReinsert)
    }

    /// The module lists the card but cannot open a session on it: mute too, its certificates stay.
    @Test func aCardThatCannotBeReadIsReset() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try cards.checkPrints(Self.reading(["Jan"]))
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        let deviceError = PKCS11ProbeResult(state: .failed(code: 0x30))
        try cards.checkPrints(deviceError)
        try deviceError.encoded.write(to: cards.resetResult, atomically: true, encoding: .utf8)
        try report(.wokeUp)
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1 && resets == 1)
        try Self.reading(["Jan"]).write(to: cards.resetResult, atomically: true, encoding: .utf8)
        try report(.wokeUp)
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .ready && resets == 2)
    }

    /// The system drops the certificates only after the reader reported the card mute.
    @Test func certificatesGoneAfterTheCardWentMuteAreAwaited() async throws {
        defer { cleanUp() }
        cards.fake.certificates = [CardMonitorTests.certificate]
        let monitor = try withheld()
        try cards.checkPrints(Self.ready)
        await cards.waitForCheck(monitor)
        try cards.checkPrints(PKCS11ProbeResult(state: .noToken))
        try Self.reading(["Jan"]).write(to: cards.resetResult, atomically: true, encoding: .utf8)
        try report(.cardInSomeReader(false))
        #expect(!monitor.isWaiting)
        cards.fake.certificates = []
        try report(.tokensChanged)
        #expect(monitor.certificates.isEmpty && monitor.isWaiting)
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 1 && resets == 1 && !monitor.isWaiting)
    }

    /// The checks after waking up ran before the card was ready: it is checked once it answers.
    @Test(arguments: [CardEvent.cardInSomeReader(true), .tokensChanged])
    func aCardThatAnswersLaterIsCheckedAgain(event: CardEvent) async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try cards.checkPrints(Self.reading(["Jan"]))
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        let missing = PKCS11ProbeResult(state: .noToken)
        try cards.checkPrints(missing)
        try missing.encoded.write(to: cards.resetResult, atomically: true, encoding: .utf8)
        try report(.wokeUp)
        await cards.waitForCheck(monitor)
        #expect(monitor.needsReinsert)
        try cards.checkPrints(Self.reading(["Jan"]))
        try report(event)
        await cards.waitForCheck(monitor)
        #expect(!monitor.needsReinsert && monitor.pkcs11State == .ready && resets == 1)
    }

    /// The first card is mute when another one is put in beside it.
    @Test func aCardPutInBesideAMuteOneIsRead() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try cards.checkPrints(Self.reading(["Jan"]))
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        try report(.cardInSomeReader(false))
        try cards.checkPrints(Self.reading(["Jan", "Petra"]))
        try report(.reader("Reader 2", cardIn: true))
        try report(.cardInSomeReader(true))
        #expect(monitor.isWaiting && monitor.certificates.count == 1)
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        #expect(monitor.certificates.count == 2)
    }

    /// A connection with other card software: what the former one read does not stay.
    @Test func anotherModuleReadsTheCardAnew() async throws {
        defer { cleanUp() }
        let monitor = try withheld()
        try cards.checkPrints(Self.reading(["Jan"]))
        monitor.systemGaveNoCertificates()
        await cards.waitForCheck(monitor)
        let unknown = PKCS11ProbeResult(state: .noToken)
        try cards.checkPrints(unknown)
        try unknown.encoded.write(to: cards.resetResult, atomically: true, encoding: .utf8)
        monitor.module = "/usr/lib/other.so"
        #expect(monitor.certificates.isEmpty && monitor.isChecking)
        await cards.waitForCheck(monitor)
        #expect(monitor.foundNothingOnCard && !monitor.needsReinsert && !monitor.isWaiting)
        #expect(checks.last?.contains("/usr/lib/other.so --reset-mute-cards --certificates") == true)
    }
}
