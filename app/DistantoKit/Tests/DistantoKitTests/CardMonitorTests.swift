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
    /// What a check that resets mute cards prints.
    var resetResult: URL { directory.appending(path: "after-reset") }
    /// Created by the card check once it read its result.
    var checkStarted: URL { directory.appending(path: "started") }
    /// A line for each card check that ran.
    var checksRun: URL { directory.appending(path: "checks") }
    /// How long the check takes, when a test changes it.
    var checkTakes: URL { directory.appending(path: "check-takes") }

    func checkCount() -> Int {
        ((try? String(contentsOf: checksRun, encoding: .utf8)) ?? "").split(separator: "\n").count
    }

    /// What the card check prints from now on (`PKCS11ProbeResult.encoded`).
    func checkPrints(_ result: PKCS11ProbeResult) throws {
        try checkPrints(result.encoded)
    }

    func checkPrints(_ output: String) throws {
        try output.write(to: checkResult, atomically: true, encoding: .utf8)
    }

    /// - Parameters:
    ///   - checkTakes: how long the card check runs, in seconds.
    ///   - fromCheck: the certificates come from the check (Linux): each one's DER is its holder's name.
    func monitor(
        checkOutput: PKCS11ProbeResult? = nil, checkTakes: String = "0", demoCard: DemoCard? = nil,
        fromCheck: Bool = false, checkTimeout: Duration = PKCS11ProbeResult.checkTimeout,
        configure: (inout CardPlatform) -> Void = { _ in }
    ) throws -> CardMonitor {
        let script = directory.appending(path: "check.sh")
        try checkPrints(checkOutput ?? PKCS11ProbeResult(state: .noToken))
        // The arguments the app's executable gets: the check argument and the module.
        // The result is the one of the card in place when the check started.
        let check = """
            [ "$1" = "\(CardMonitor.checkArgument)" ] || exit 1
            result=$(cat '\(checkResult.path)')
            case "$*" in *--reset-mute-cards*) result=$(cat '\(resetResult.path)') ;; esac
            touch '\(checkStarted.path)'
            echo "$*" >> '\(checksRun.path)'
            sleep \(checkTakes)
            printf '%s' "$result"

            """
        try writeScript(check, to: script)
        let fake = fake
        var platform = CardPlatform(
            readCertificates: {
                fake.reads += 1
                return fake.certificates
            },
            watch: { report in
                fake.report = report
                return nil
            },
            checkExecutable: script, logger: .none, demoCard: demoCard,
            certificatesFromCheck: fromCheck ? Self.describe : nil, checkTimeout: checkTimeout)
        configure(&platform)
        return CardMonitor(platform: platform)
    }

    @Sendable nonisolated static func describe(_ reading: PKCS11CardReading) -> [CardCertificate] {
        reading.certificates.map {
            CardCertificate(
                tokenID: "slot", holderName: String(bytes: $0.der, encoding: .utf8) ?? "?",
                sha1: String(repeating: "\($0.der.count % 10)", count: 40),
                extendedKeyUsages: [CardCertificate.smartCardLogonOID])
        }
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

    @Test func aCardChangeChecksOnce() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let info = PKCS11ModuleInfo(module: "Example module", token: "Example card")
        let monitor = try monitor(checkOutput: PKCS11ProbeResult(state: .ready, reader: "Reader 1", info: info))
        monitor.module = "/usr/lib/pkcs11.so"
        // The app picks the module of the new card when the cards change (`AppModel.refreshMiddleware`).
        monitor.onChange = { monitor.module = "/usr/lib/other-pkcs11.so" }
        let report = try #require(fake.report)
        fake.certificates = [Self.certificate]
        report(.tokensChanged)
        await waitForCheck(monitor)
        #expect(checkCount() == 1 && monitor.moduleInfo == info)

        // Waking up with other cards checks them once too; with the same cards it checks them again.
        monitor.onChange = nil
        fake.certificates = []
        report(.tokensChanged)
        #expect(monitor.moduleInfo == nil && monitor.pkcs11State == nil)
        fake.certificates = [Self.certificate]
        report(.wokeUp)
        await waitForCheck(monitor)
        report(.wokeUp)
        await waitForCheck(monitor)
        #expect(checkCount() == 3)

        // Another module: what the last one said is not kept.
        monitor.module = "/usr/lib/third-pkcs11.so"
        #expect(monitor.moduleInfo == nil && monitor.isChecking)
        await waitForCheck(monitor)
        #expect(checkCount() == 4 && monitor.moduleInfo == info)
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

    /// macOS reads the tokens again (e.g. after waking up) while the card stays in the reader: its
    /// certificates go for a moment, the card is being read meanwhile, not found empty.
    @Test func certificatesGoneWhileTheCardStaysAreBeingRead() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor()
        let report = try #require(fake.report)
        fake.certificates = [Self.certificate]
        report(.cardInSomeReader(true))
        report(.tokensChanged)
        #expect(!monitor.isReadingCard && !monitor.foundNothingOnCard)

        fake.certificates = []
        report(.tokensChanged)
        #expect(monitor.isReadingCard && !monitor.foundNothingOnCard)
        fake.certificates = [Self.certificate]
        report(.tokensChanged)
        #expect(!monitor.isReadingCard && monitor.certificates.count == 1)

        // Taken out: the certificates go, nothing is being read.
        fake.certificates = []
        report(.tokensChanged)
        report(.reader("Reader 1", cardIn: false))
        report(.cardInSomeReader(false))
        #expect(!monitor.isReadingCard && !monitor.foundNothingOnCard)
    }

    /// Two readers: the sign-in card taken out while another card stays in the other reader. Its
    /// certificates went with it: nothing is being read (whichever the system reports first).
    @Test(arguments: [true, false])
    func aCardTakenOutBesideAnotherIsNotReadAgain(readerFirst: Bool) throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor()
        let report = try #require(fake.report)
        fake.certificates = [Self.certificate]
        report(.cardInSomeReader(true))
        report(.tokensChanged)
        fake.certificates = []
        if readerFirst { report(.reader("Reader 1", cardIn: false)) }
        report(.tokensChanged)
        if !readerFirst { report(.reader("Reader 1", cardIn: false)) }
        #expect(!monitor.isReadingCard && monitor.isCardInReader && monitor.foundNothingOnCard)
    }

    @Test func aDemoCardNeedsNoPlatform() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let monitor = try monitor(demoCard: DemoCard(holder: "Jan Novák"))
        #expect(monitor.certificates.map(\.holderName) == ["Jan Novák"] && monitor.pkcs11State == .ready)
        #expect(fake.report == nil && fake.reads == 0)
    }
}
