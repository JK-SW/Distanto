import Foundation
import Testing

@testable import DistantoKit

/// The cards where no system store lists their certificates (Linux): the check reads them.
extension CardMonitorTests {
    func reading(_ names: [String], state: PKCS11CardState = .ready) -> String {
        PKCS11CardReading(
            result: PKCS11ProbeResult(state: state, reader: "Reader 1"),
            certificates: names.map { .init(der: Data($0.utf8), slot: 0, hasKey: true) }
        ).encoded
    }

    @Test func theCheckReadsTheCertificates() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(fromCheck: true)
        var changes = 0
        monitor.onChange = { changes += 1 }
        let report = try #require(fake.report)
        #expect(!monitor.isChecking, "without a module nothing is read")

        try checkPrints(reading(["Jan Novák"]))
        monitor.module = "/usr/lib/pkcs11.so"
        await waitForCheck(monitor)
        #expect(monitor.certificates.map(\.holderName) == ["Jan Novák"] && changes == 1)
        #expect(monitor.pkcs11State == .ready && monitor.tokenReader == "Reader 1")
        // The check that found the certificates is the check of these cards: no second one.
        #expect(checkCount() == 1 && fake.reads == 0)

        // A card change: only the check tells what is on the cards now; the last check was of others.
        try checkPrints(reading(["Jan Novák", "Eva Nová"]))
        report(.tokensChanged)
        #expect(monitor.isChecking && monitor.pkcs11State == nil && monitor.tokenReader == nil)
        await waitForCheck(monitor)
        #expect(monitor.certificates.count == 2 && changes == 2 && checkCount() == 2)

        // A check that failed (the card busy, the driver stopped) says nothing about the cards.
        try checkPrints(reading([], state: .failed(code: 5)))
        report(.tokensChanged)
        await waitForCheck(monitor)
        #expect(monitor.certificates.count == 2 && changes == 2 && monitor.pkcs11State == .failed(code: 5))
        try checkPrints(reading(["Jan Novák", "Eva Nová"]))

        // The same cards again: nothing changes.
        report(.tokensChanged)
        await waitForCheck(monitor)
        #expect(changes == 2 && monitor.pkcs11State == .ready)

        // No card in any reader: the certificates go at once; one check (after the change of the
        // cards is reported) confirms it.
        try checkPrints(reading([], state: .noToken))
        let checks = checkCount()
        report(.reader("Reader 1", cardIn: false))
        report(.cardInSomeReader(false))
        #expect(monitor.certificates.isEmpty && changes == 3 && !monitor.isChecking && monitor.pkcs11State == nil)
        report(.tokensChanged)
        await waitForCheck(monitor)
        #expect(monitor.pkcs11State == .noToken && changes == 3 && checkCount() == checks + 1)

        // A module that cannot be loaded reaches no card: the certificates read through another go.
        try checkPrints(reading(["Jan Novák"]))
        report(.tokensChanged)
        await waitForCheck(monitor)
        try checkPrints(PKCS11ProbeResult(state: .moduleNotLoadable))
        report(.tokensChanged)
        await waitForCheck(monitor)
        #expect(monitor.certificates.isEmpty && monitor.pkcs11State == .moduleNotLoadable)

        // Without a module no card can be read.
        try checkPrints(reading(["Jan Novák"]))
        report(.tokensChanged)
        await waitForCheck(monitor)
        monitor.module = nil
        #expect(monitor.certificates.isEmpty && monitor.pkcs11State == nil)
    }

    /// A card the module does not see (e.g. a generic module, not the card issuer's): the reader holds
    /// a card, but once the check ended nothing is read or checked and no certificate is found.
    @Test func aCardTheModuleDoesNotSeeIsInTheReader() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(fromCheck: true)
        let report = try #require(fake.report)
        try checkPrints(reading([], state: .noToken))
        monitor.module = "/usr/lib/pkcs11.so"
        await waitForCheck(monitor)
        #expect(!monitor.isCardInReader)

        report(.cardInSomeReader(true))
        #expect(monitor.isCardInReader && (monitor.isReadingCard || monitor.isCheckPending))
        await waitForCheck(monitor)
        #expect(monitor.isCardInReader && !monitor.isReadingCard && !monitor.isCheckPending)
        #expect(monitor.certificates.isEmpty && monitor.pkcs11State == .noToken)

        // A check that failed (timed out, the card busy) says nothing about the card.
        try checkPrints(reading([], state: .failed(code: 5)))
        report(.tokensChanged)
        await waitForCheck(monitor)
        #expect(monitor.isCardInReader && !monitor.foundNothingOnCard)
        try checkPrints(reading([], state: .noToken))
        report(.tokensChanged)
        #expect(!monitor.foundNothingOnCard, "while it is checked")
        await waitForCheck(monitor)
        #expect(monitor.foundNothingOnCard)

        // A token without certificates (a card the module knows, nothing on it) is found empty too.
        try checkPrints(reading([], state: .ready))
        report(.tokensChanged)
        await waitForCheck(monitor)
        #expect(monitor.foundNothingOnCard)

        // A card that stops answering for a moment (after a reset) is no removal: nothing is dropped.
        try checkPrints(reading(["Jan Novák"]))
        report(.tokensChanged)
        await waitForCheck(monitor)
        let checks = checkCount()
        report(.cardInSomeReader(false))
        #expect(monitor.certificates.count == 1 && monitor.pkcs11State == .ready && !monitor.isChecking)
        report(.cardInSomeReader(true))
        #expect(checkCount() == checks && monitor.certificates.count == 1)

        report(.reader("Reader 1", cardIn: false))
        report(.cardInSomeReader(false))
        #expect(!monitor.isCardInReader && !monitor.foundNothingOnCard && monitor.certificates.isEmpty)
    }

    /// A card in one reader taken out or replaced: its certificates go at once, also when another
    /// card stays in a reader (the next check reads that one again).
    @Test func aCardTakenOutTakesItsCertificates() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(fromCheck: true)
        let report = try #require(fake.report)
        try checkPrints(reading(["Jan Novák", "Eva Nová"]))
        monitor.module = "/usr/lib/pkcs11.so"
        await waitForCheck(monitor)
        #expect(monitor.certificates.count == 2)
        report(.reader("Reader 2", cardIn: false))
        #expect(monitor.certificates.isEmpty && monitor.pkcs11State == nil)
        report(.cardInSomeReader(true))
        #expect(monitor.isReadingCard)
        try checkPrints(reading(["Jan Novák"]))
        report(.tokensChanged)
        await waitForCheck(monitor)
        #expect(monitor.certificates.map(\.holderName) == ["Jan Novák"] && !monitor.isReadingCard)
    }

    /// A card put in: "reading the card" until the check read it, also when it has none for us.
    @Test func aCardPutInIsBeingReadUntilChecked() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(fromCheck: true)
        let report = try #require(fake.report)
        try checkPrints(reading([], state: .noToken))
        monitor.module = "/usr/lib/pkcs11.so"
        await waitForCheck(monitor)
        try checkPrints(reading([]))
        report(.reader("Reader 1", cardIn: true))
        report(.cardInSomeReader(true))
        #expect(monitor.isReadingCard)
        report(.tokensChanged)
        await waitForCheck(monitor)
        #expect(!monitor.isReadingCard && monitor.certificates.isEmpty && monitor.pkcs11State == .ready)
    }

    /// Another card put in keeps the certificates of the one still inserted; the readers found at
    /// start after the first check are no card being read.
    @Test func aCardPutInKeepsTheOthers() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(fromCheck: true)
        var changes = 0
        monitor.onChange = { changes += 1 }
        let report = try #require(fake.report)
        try checkPrints(reading(["Jan Novák"]))
        monitor.module = "/usr/lib/pkcs11.so"
        await waitForCheck(monitor)
        report(.cardInSomeReader(true))  // the first round of the readers, after the check
        #expect(!monitor.isReadingCard)
        let jan = Set(monitor.certificates.map(\.sha1))
        #expect(monitor.confirmedSHA1s == jan && !monitor.isCheckPending)
        report(.reader("Reader 2", cardIn: true))
        #expect(monitor.certificates.count == 1 && changes == 1 && monitor.pkcs11State == nil)
        // The card still inserted stays confirmed while the new one is checked.
        #expect(monitor.confirmedSHA1s == jan && monitor.isCheckPending)
        report(.cardInSomeReader(true))
        #expect(monitor.isReadingCard, "the new card is being read")
        // Connecting meanwhile waits for the check of the cards now (it starts once the change settled).
        let state = Task { await monitor.currentState() }
        try await Task.sleep(for: .milliseconds(300))
        try checkPrints(reading(["Jan Novák", "Eva Nová"]))
        report(.tokensChanged)
        #expect(await state.value?.state == .ready)
        #expect(monitor.certificates.count == 2 && changes == 2 && !monitor.isReadingCard)
        #expect(monitor.confirmedSHA1s == Set(monitor.certificates.map(\.sha1)))
        // Taken out: no longer confirmed (put in again, it is checked again).
        report(.reader("Reader 1", cardIn: false))
        report(.cardInSomeReader(false))
        #expect(monitor.confirmedSHA1s.isEmpty)
    }

    /// A card put in right after the first check found none, before the first round of the readers
    /// (which reports no change): it is read and checked.
    @Test func aCardPutInRightAfterTheFirstCheckIsChecked() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(fromCheck: true)
        let report = try #require(fake.report)
        try checkPrints(reading([], state: .noToken))
        monitor.module = "/usr/lib/pkcs11.so"
        await waitForCheck(monitor)
        try checkPrints(reading(["Jan Novák"]))
        report(.cardInSomeReader(true))  // the first round of the readers
        #expect(monitor.isReadingCard && monitor.isChecking)
        await waitForCheck(monitor)
        #expect(monitor.certificates.map(\.holderName) == ["Jan Novák"] && !monitor.isReadingCard)
    }

    /// The readers found at start after a check that found no certificates for us (a card without
    /// them): that card was read, nothing is being read.
    @Test func aCardCheckedAtStartIsNotBeingRead() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(fromCheck: true)
        let report = try #require(fake.report)
        try checkPrints(reading([]))
        monitor.module = "/usr/lib/pkcs11.so"
        await waitForCheck(monitor)
        #expect(monitor.certificates.isEmpty && monitor.pkcs11State == .ready)
        report(.cardInSomeReader(true))  // the first round of the readers, after the check
        #expect(!monitor.isReadingCard)
    }

    /// A card taken out while its first check runs (nothing known yet): that check is of a card no
    /// longer there and is not used; the change of the cards reported next reads them again.
    @Test func aCheckOfACardTakenOutMeanwhileIsNotUsed() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(checkTakes: "0.5", fromCheck: true)
        let report = try #require(fake.report)
        try checkPrints(reading(["Jan Novák"]))
        monitor.module = "/usr/lib/pkcs11.so"
        try await Task.sleep(for: .milliseconds(200))
        report(.reader("Reader 1", cardIn: false))
        await waitForCheck(monitor)
        #expect(monitor.certificates.isEmpty && monitor.pkcs11State == nil)
    }

    /// Connecting while a check runs that a card put in made outdated: after it, the check of the
    /// cards now is awaited (it starts once the change settled), not just the outdated one.
    @Test func connectingWaitsForTheCheckDueAfterAnOutdatedOne() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(checkTakes: "0.5", fromCheck: true)
        let report = try #require(fake.report)
        try checkPrints(reading(["Jan Novák"]))
        monitor.module = "/usr/lib/pkcs11.so"
        try await Task.sleep(for: .milliseconds(100))
        report(.reader("Reader 2", cardIn: true))
        let state = Task { await monitor.currentState() }
        try await Task.sleep(for: .milliseconds(800))  // the outdated check ended (dropped)
        #expect(monitor.pkcs11State == nil)
        try checkPrints(reading(["Jan Novák", "Eva Nová"]))
        report(.tokensChanged)
        #expect(await state.value?.reader == "Reader 1")
        #expect(monitor.certificates.count == 2)
    }

    /// More output than a pipe holds: the app reads it while the check runs (else the check waits).
    @Test func aLongReadingArrivesWhole() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(fromCheck: true)
        let names = (0..<40).map { "\($0) " + String(repeating: "x", count: 4096) }
        try checkPrints(reading(names))
        monitor.module = "/usr/lib/pkcs11.so"
        await waitForCheck(monitor)
        #expect(monitor.certificates.count == 40 && monitor.pkcs11State == .ready)
    }

    @Test func aCheckThatTakesTooLongIsStopped() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(checkTakes: "10", fromCheck: true, checkTimeout: .milliseconds(500))
        try checkPrints(reading(["Jan Novák"]))
        monitor.module = "/usr/lib/pkcs11.so"
        await waitForCheck(monitor)
        #expect(monitor.pkcs11State == .failed(code: PKCS11ProbeResult.timedOutCode) && monitor.certificates.isEmpty)
    }
}
