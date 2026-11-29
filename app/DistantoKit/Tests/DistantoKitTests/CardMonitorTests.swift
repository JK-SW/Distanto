import Foundation
import Testing

@testable import DistantoKit

/// The card monitor with a platform the test controls and a script in place of the card check.
@MainActor
struct CardMonitorTests {
    final class FakePlatform {
        var certificates: [CardCertificate] = []
        var report: (@MainActor @Sendable (CardEvent) -> Void)?
        var reads = 0
    }

    let directory: URL
    let fake = FakePlatform()

    init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "cards-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static let certificate = CardCertificate(
        tokenID: "token", holderName: "Jan Novák", sha1: String(repeating: "a", count: 40),
        extendedKeyUsages: [CardCertificate.smartCardLogonOID])

    var checkResult: URL { directory.appending(path: "result") }
    /// Created by the card check once it read its result.
    var checkStarted: URL { directory.appending(path: "started") }

    /// What the card check prints from now on (`PKCS11ProbeResult.encoded`).
    func checkPrints(_ result: PKCS11ProbeResult) throws {
        try result.encoded.write(to: checkResult, atomically: true, encoding: .utf8)
    }

    /// - Parameter checkTakes: how long the card check runs, in seconds.
    func monitor(
        checkOutput: PKCS11ProbeResult? = nil, checkTakes: String = "0", demoCardHolder: String? = nil
    ) throws -> CardMonitor {
        let script = directory.appending(path: "check.sh")
        try checkPrints(checkOutput ?? PKCS11ProbeResult(state: .noToken))
        // The arguments the app's executable gets: the check argument and the module.
        // The result is the one of the card in place when the check started.
        let check = """
            [ "$1" = "\(CardMonitor.checkArgument)" ] || exit 1
            result=$(cat '\(checkResult.path)')
            touch '\(checkStarted.path)'
            sleep \(checkTakes)
            printf '%s' "$result"

            """
        try ("#!/bin/sh\n" + check).write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let fake = fake
        let platform = CardPlatform(
            readCertificates: {
                fake.reads += 1
                return fake.certificates
            },
            watch: { report in
                fake.report = report
                return nil
            },
            checkExecutable: script, logger: .none, demoCardHolder: demoCardHolder)
        return CardMonitor(platform: platform)
    }

    func waitForCheck(_ monitor: CardMonitor) async {
        var waited = 0
        while monitor.isChecking, waited < 400 {
            try? await Task.sleep(for: .milliseconds(25))
            waited += 1
        }
        #expect(!monitor.isChecking, "the card check did not end")
    }

    @Test func readsTheCardsWhenTheyChange() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(checkOutput: PKCS11ProbeResult(state: .ready, reader: "Reader 1"))
        var changes = 0
        monitor.onChange = { changes += 1 }
        #expect(monitor.certificates.isEmpty && fake.reads == 1)
        let report = try #require(fake.report)

        // Without a module nothing is checked.
        fake.certificates = [Self.certificate]
        report(.tokensChanged)
        #expect(monitor.certificates == [Self.certificate] && changes == 1 && !monitor.isChecking)

        monitor.module = "/usr/lib/pkcs11.so"
        #expect(monitor.isChecking)
        await waitForCheck(monitor)
        #expect(monitor.pkcs11State == .ready && monitor.tokenReader == "Reader 1")
        let state = await monitor.currentState()
        #expect(state?.state == .ready)

        // The same cards again change nothing; waking up reads and checks again.
        report(.tokensChanged)
        #expect(changes == 1)
        report(.wokeUp)
        #expect(fake.reads == 4 && monitor.isChecking)
        await waitForCheck(monitor)

        fake.certificates = []
        report(.tokensChanged)
        #expect(monitor.certificates.isEmpty && changes == 2 && monitor.pkcs11State == nil)
    }

    @Test func aCheckOfARemovedCardIsNotUsed() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(checkOutput: PKCS11ProbeResult(state: .ready, reader: "Reader 1"), checkTakes: "0.5")
        monitor.module = "/usr/lib/pkcs11.so"
        let report = try #require(fake.report)
        fake.certificates = [Self.certificate]
        report(.tokensChanged)
        #expect(monitor.isChecking)
        fake.certificates = []
        report(.tokensChanged)
        await waitForCheck(monitor)
        #expect(monitor.pkcs11State == nil && monitor.tokenReader == nil)
        let state = await monitor.currentState()
        #expect(state == nil)
    }

    @Test func connectingWaitsForTheCheckOfTheCardNowInserted() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(checkOutput: PKCS11ProbeResult(state: .ready, reader: "Reader 1"), checkTakes: "0.5")
        monitor.module = "/usr/lib/pkcs11.so"
        let report = try #require(fake.report)
        fake.certificates = [Self.certificate]
        report(.tokensChanged)
        // Another card in another reader while the first one is checked (once that check started).
        var waited = 0
        while !FileManager.default.fileExists(atPath: checkStarted.path), waited < 400 {
            try await Task.sleep(for: .milliseconds(10))
            waited += 1
        }
        try checkPrints(PKCS11ProbeResult(state: .ready, reader: "Reader 2"))
        fake.certificates = [
            CardCertificate(
                tokenID: "other", holderName: "Jan Novák", sha1: String(repeating: "b", count: 40),
                extendedKeyUsages: [CardCertificate.smartCardLogonOID])
        ]
        report(.tokensChanged)
        let state = await monitor.currentState()
        #expect(state?.reader == "Reader 2")
        await waitForCheck(monitor)
        #expect(monitor.tokenReader == "Reader 2")
    }

    @Test func saysACardIsBeingRead() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor()
        var readers: [String] = []
        monitor.onReaderChange = { reader, present in readers.append("\(reader) \(present)") }
        let report = try #require(fake.report)
        report(.cardInSomeReader(true))
        #expect(monitor.isReadingCard)
        report(.reader("Reader 1", cardIn: true))
        #expect(readers == ["Reader 1 true"])
        fake.certificates = [Self.certificate]
        report(.tokensChanged)
        #expect(!monitor.isReadingCard)
    }

    @Test func aDemoCardNeedsNoPlatform() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(demoCardHolder: "Jan Novák")
        #expect(monitor.certificates.map(\.holderName) == ["Jan Novák"] && monitor.pkcs11State == .ready)
        #expect(fake.report == nil && fake.reads == 0)
    }
}
