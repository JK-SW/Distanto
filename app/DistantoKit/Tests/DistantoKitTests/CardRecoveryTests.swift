import CPKCS11
import Foundation
import Testing

@testable import DistantoKit

/// A card that stops answering after the Mac slept, and certificates the system does not hand out.
@MainActor
struct CardRecoveryTests {
    static let module = "/usr/lib/pkcs11.so"
    static let ready = PKCS11ProbeResult(state: .ready, reader: "Reader 1")
    let cards: CardMonitorTests

    init() throws { cards = try CardMonitorTests() }

    func cleanUp() { try? FileManager.default.removeItem(at: cards.directory) }

    var checks: [String] {
        ((try? String(contentsOf: cards.checksRun, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }
    var resets: Int { checks.filter { $0.contains("--reset-mute-cards") }.count }

    /// What the system reports about the cards.
    func report(_ event: CardEvent) throws {
        let report = try #require(cards.fake.report)
        report(event)
    }

    /// A monitor with a card the system lists and the module does not see until it is reset.
    func muteCard(afterReset: PKCS11ProbeResult) throws -> CardMonitor {
        try afterReset.encoded.write(to: cards.resetResult, atomically: true, encoding: .utf8)
        cards.fake.certificates = [CardMonitorTests.certificate]
        return try cards.monitor { $0.canResetCards = true }
    }

    @Test func aMuteCardIsResetOnce() async throws {
        defer { cleanUp() }
        let monitor = try muteCard(afterReset: Self.ready)
        var recovered = 0
        monitor.onRecovered = { recovered += 1 }
        monitor.module = Self.module
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .ready && monitor.tokenReader == "Reader 1" && recovered == 1)
        #expect(checks.count == 2 && resets == 1)

        // Mute again after the next sleep: reset again.
        try report(.wokeUp)
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .ready && resets == 2)
    }

    @Test func aResetThatDoesNotHelpIsNotRepeated() async throws {
        defer { cleanUp() }
        let monitor = try muteCard(afterReset: PKCS11ProbeResult(state: .noToken))
        monitor.module = Self.module
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .noToken && resets == 1)
        // The reset itself may be reported as a change of the cards.
        let report = try #require(cards.fake.report)
        cards.fake.certificates = []
        report(.tokensChanged)
        cards.fake.certificates = [CardMonitorTests.certificate]
        report(.tokensChanged)
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .noToken && checks.count == 3 && resets == 1)
        report(.wokeUp)
        await cards.waitForCheck(monitor)
        #expect(resets == 2)
    }

    /// The check with the reset hangs: the card is still known to be missing, not ready.
    @Test func aFailedCheckAfterTheResetSaysNothing() async throws {
        defer { cleanUp() }
        let failed = PKCS11ProbeResult(state: .failed(code: PKCS11ProbeResult.timedOutCode))
        let monitor = try muteCard(afterReset: failed)
        monitor.module = Self.module
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .noToken && monitor.needsReinsert && resets == 1)
    }

    @Test func noResetWhileAConnectionRuns() async throws {
        defer { cleanUp() }
        let monitor = try muteCard(afterReset: Self.ready)
        var connected = true
        monitor.mayReset = { !connected }
        monitor.module = Self.module
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .noToken && resets == 0)
        // Once it ended the card is checked again and reset.
        #expect(monitor.needsReinsert)
        connected = false
        monitor.connectionEnded(cardNotFound: false)
        #expect(monitor.isChecking && !monitor.needsReinsert)  // not told before the new check
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .ready && resets == 1)
        // A connection that ended with a working card needs no check, one that did not find it does.
        monitor.connectionEnded(cardNotFound: false)
        #expect(!monitor.isChecking)
        monitor.connectionEnded(cardNotFound: true)
        #expect(monitor.isChecking)
        await cards.waitForCheck(monitor)
    }

    /// The remote computer used the card while it was checked (after waking up): the check timed out.
    @Test func aCheckThatFailedDuringAConnectionIsRepeatedAfterIt() async throws {
        defer { cleanUp() }
        let monitor = try muteCard(afterReset: Self.ready)
        var recovered = 0
        monitor.onRecovered = { recovered += 1 }
        try cards.checkPrints(PKCS11ProbeResult(state: .failed(code: PKCS11ProbeResult.timedOutCode)))
        monitor.module = Self.module
        await cards.waitForCheck(monitor)
        #expect(monitor.tokenReader == nil && resets == 0)
        try cards.checkPrints(Self.ready)
        monitor.connectionEnded(cardNotFound: false)
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .ready && monitor.tokenReader == "Reader 1" && resets == 0)
        #expect(recovered == 1)
    }

    /// The remote computer resets the card: mute for a moment, then it answers again.
    @Test func aCardAnsweringAgainIsNotCheckedWhileAConnectionRuns() async throws {
        defer { cleanUp() }
        let monitor = try muteCard(afterReset: Self.ready)
        var connected = true
        monitor.mayReset = { !connected }
        try cards.checkPrints(PKCS11ProbeResult(state: .failed(code: PKCS11ProbeResult.timedOutCode)))
        monitor.module = Self.module
        await cards.waitForCheck(monitor)
        try report(.cardInSomeReader(false))
        try report(.cardInSomeReader(true))
        #expect(!monitor.isChecking && checks.count == 1)
        connected = false
        try report(.cardInSomeReader(false))
        try report(.cardInSomeReader(true))
        #expect(monitor.isChecking)
        await cards.waitForCheck(monitor)
        #expect(checks.count == 2)
    }

    /// The check after waking up did not find the card and the connection goes on: others may start.
    @Test func theCardIsCheckedAgainForAnotherConnection() async throws {
        defer { cleanUp() }
        let monitor = try muteCard(afterReset: Self.ready)
        var connected = true
        monitor.mayReset = { !connected }
        monitor.module = Self.module
        await cards.waitForCheck(monitor)
        #expect(monitor.needsReinsert)
        try cards.checkPrints(Self.ready)
        monitor.checkAgainDuringConnection()
        #expect(monitor.isChecking && !monitor.needsReinsert)
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .ready && resets == 0 && checks.count == 2)
        monitor.checkAgainDuringConnection()  // it works
        #expect(!monitor.isChecking)
        connected = false
    }

    /// The module may wait for a card taken out for a long time: nothing is checked without a card, and
    /// one put in again is not kept waiting.
    @Test func aCheckOfACardTakenOutIsStopped() async throws {
        defer { cleanUp() }
        cards.fake.certificates = [CardMonitorTests.certificate]
        let monitor = try cards.monitor(checkOutput: Self.ready, checkTakes: "30")
        try report(.reader("Reader 1", cardIn: true))
        try report(.cardInSomeReader(true))
        monitor.module = Self.module
        #expect(monitor.isChecking)
        let start = ContinuousClock.now
        cards.fake.certificates = []
        try report(.reader("Reader 1", cardIn: false))
        try report(.cardInSomeReader(false))
        try report(.tokensChanged)
        await cards.waitForCheck(monitor)
        #expect(ContinuousClock.now - start < .seconds(8))
        #expect(!monitor.isReadingCard && monitor.pkcs11State == nil && monitor.certificates.isEmpty)
    }

    /// Put in again before the system reports it gone (or another card stays in another reader): the
    /// check waiting for the card taken out is stopped, and the card is checked anew.
    @Test(arguments: [true, false])
    func aCardPutInAgainDoesNotWaitForTheOldCheck(sameReader: Bool) async throws {
        defer { cleanUp() }
        cards.fake.certificates = [CardMonitorTests.certificate]
        let monitor = try cards.monitor(checkOutput: Self.ready, checkTakes: "$(cat '\(cards.checkTakes.path)')")
        try "30".write(to: cards.checkTakes, atomically: true, encoding: .utf8)
        if !sameReader { try report(.reader("Reader 2", cardIn: true)) }
        try report(.reader("Reader 1", cardIn: true))
        try report(.cardInSomeReader(true))
        monitor.module = Self.module
        for _ in 0..<400 where checks.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
        try "0".write(to: cards.checkTakes, atomically: true, encoding: .utf8)
        let start = ContinuousClock.now
        try report(.reader("Reader 1", cardIn: false))
        if sameReader { try report(.reader("Reader 1", cardIn: true)) }
        await cards.waitForCheck(monitor)
        #expect(ContinuousClock.now - start < .seconds(8))
        #expect(monitor.pkcs11State == .ready && checks.count == 2)
    }

    /// Another card is taken out while a mute one is about to be reset: it is reset by the next check.
    @Test func aStoppedResetIsTriedAgain() async throws {
        defer { cleanUp() }
        try Self.ready.encoded.write(to: cards.resetResult, atomically: true, encoding: .utf8)
        cards.fake.certificates = [CardMonitorTests.certificate]
        // Only the check with the reset takes long, until the card is taken out.
        let takes = "$(case \"$*\" in (*--reset-mute-cards*) cat '\(cards.checkTakes.path)' ;; (*) echo 0 ;; esac)"
        try "30".write(to: cards.checkTakes, atomically: true, encoding: .utf8)
        let monitor = try cards.monitor(checkTakes: takes) { $0.canResetCards = true }
        try report(.reader("Reader 1", cardIn: true))
        try report(.reader("Reader 2", cardIn: true))
        monitor.module = Self.module
        for _ in 0..<400 where resets == 0 { try await Task.sleep(for: .milliseconds(25)) }
        try "0".write(to: cards.checkTakes, atomically: true, encoding: .utf8)
        try report(.reader("Reader 2", cardIn: false))
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .ready && resets == 2)
    }

    /// The card answers again while the check after a connection runs: it is checked once more.
    @Test func aCardAnsweringDuringTheCheckAfterAConnectionIsCheckedAgain() async throws {
        defer { cleanUp() }
        let monitor = try muteCard(afterReset: PKCS11ProbeResult(state: .noToken))
        var connected = true
        monitor.mayReset = { !connected }
        monitor.module = Self.module
        await cards.waitForCheck(monitor)
        connected = false
        monitor.connectionEnded(cardNotFound: false)
        try cards.checkPrints(PKCS11ProbeResult(state: .noToken))
        try report(.cardInSomeReader(false))
        try report(.cardInSomeReader(true))
        await cards.waitForCheck(monitor)
        // Before the connection ended, after it (with the reset), and for the card answering again.
        #expect(checks.count == 4 && resets == 1)
    }

    @Test func aWorkingCardIsNeverReset() async throws {
        defer { cleanUp() }
        let monitor = try muteCard(afterReset: Self.ready)
        var recovered = 0
        monitor.onRecovered = { recovered += 1 }
        try cards.checkPrints(Self.ready)
        monitor.module = Self.module
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .ready && resets == 0 && recovered == 0)
    }

    @Test func aPlatformWithoutResetsOnlyChecks() async throws {
        defer { cleanUp() }
        cards.fake.certificates = [CardMonitorTests.certificate]
        let monitor = try cards.monitor()
        monitor.module = Self.module
        await cards.waitForCheck(monitor)
        #expect(monitor.pkcs11State == .noToken && checks == ["--check-card \(Self.module)"])
    }

    // MARK: - The check process

    @Test(arguments: [true, false], [true, false])
    func theRequestTravelsAsArguments(resets: Bool, reads: Bool) {
        let request = CardCheckRequest(module: "/m.dylib", resetsMuteCards: resets, readsCertificates: reads)
        #expect(CardCheckRequest(arguments: request.arguments) == request)
    }

    @Test func otherArgumentsAreNoCheck() {
        #expect(CardCheckRequest(arguments: []) == nil)
        #expect(CardCheckRequest(arguments: ["--check-card"]) == nil)
        #expect(CardCheckRequest(arguments: ["--askpass", "/m.dylib"]) == nil)
        #expect(CardCheckRequest(module: "/nonexistent.dylib").run().hasPrefix("-1 0"))
    }

    /// Only a card that gives no reply at all is mute; any status (6D00 too) is an answer.
    @Test func onlyACardWithoutAReplyIsMute() {
        #expect(cg_card_is_mute(0, 0) == 1)
        #expect(cg_card_is_mute(0, 2) == 0 && cg_card_is_mute(0, 10) == 0)
        let sharingViolation = Int32(bitPattern: 0x8010_000B)
        #expect(cg_card_is_mute(sharingViolation, 0) == 0)
    }
}
