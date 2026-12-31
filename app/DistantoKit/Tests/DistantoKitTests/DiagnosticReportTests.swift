import Foundation
import Testing

@testable import DistantoKit

/// The saved log: the diagnostic information and the archive.
struct DiagnosticReportTests {
    @Test func text() {
        let report = DiagnosticReport(sections: [
            .init("Mac", [("macOS", "Version 26.2"), ("Model", "Mac15,3")]),
            .init("Card", [("Module", "Example\nCorp")]),
        ])
        #expect(report.text == "[Mac]\nmacOS: Version 26.2\nModel: Mac15,3\n\n[Card]\nModule: Example Corp\n")
    }

    /// The readers on Linux are read after the rest.
    @Test func replacesOneValue() {
        let report = DiagnosticReport(sections: [
            .init("Mac", [("Readers", "other")]), .init("Card", [("Readers", "?"), ("Module", "Example")]),
        ])
        #expect(
            report.replacing("Readers", in: "Card", with: "Reader 1")
                == DiagnosticReport(sections: [
                    .init("Mac", [("Readers", "other")]),
                    .init("Card", [("Readers", "Reader 1"), ("Module", "Example")]),
                ]))
        #expect(report.replacing("Readers", in: "Nothing", with: "x") == report)
    }

    @Test func pathWithoutTheUserName() {
        #expect(DiagnosticReport.anonymizedPath("/Users/jane/lib/m.dylib", home: "/Users/jane") == "~/lib/m.dylib")
        #expect(DiagnosticReport.anonymizedPath("/Users/janet/m.dylib", home: "/Users/jane") == "/Users/janet/m.dylib")
        #expect(
            DiagnosticReport.anonymizedPath("/usr/local/lib/m.dylib", home: "/Users/jane/") == "/usr/local/lib/m.dylib")
    }

    @Test func time() throws {
        let date = Date(timeIntervalSince1970: 1_795_000_000)
        let prague = try #require(TimeZone(identifier: "Europe/Prague"))
        #expect(DiagnosticReport.time(date, timeZone: prague) == "2026-11-18 11:06:40 UTC (local time UTC+01:00)")
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        #expect(DiagnosticReport.time(date, timeZone: newYork).hasSuffix("(local time UTC-05:00)"))
    }

    /// The saved log's archive (macOS: ditto, Linux: `ZipArchive`).
    @Test func archive() throws {
        let data = try LogArchive.make(
            folder: "Distanto-log-2026-11-26-1639",
            files: [("important.txt", Data("a\n".utf8)), ("connection.log", Data("b\n".utf8))])
        let files = try ZipArchiveTests.files(in: data)
        #expect(files["Distanto-log-2026-11-26-1639/important.txt"] == "a\n")
        #expect(files["Distanto-log-2026-11-26-1639/connection.log"] == "b\n")
        #expect(LogArchive.name(at: Date(timeIntervalSince1970: 0)).hasSuffix(".zip"))
    }

    /// The sign-in certificate in the diagnostics: the key, its use and validity, never its holder.
    @Test func describesTheCertificateWithoutItsHolder() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let certificate = CardCertificate(
            tokenID: "t", holderName: "Jan Novák", sha1: String(repeating: "0", count: 40),
            extendedKeyUsages: [CardCertificate.smartCardLogonOID], notBefore: nil,
            notAfter: Date(timeIntervalSince1970: 1_799_000_000))
        let text = AppModel.describe(certificate, key: "RSA 2048", now: now)
        #expect(text.hasPrefix("RSA 2048, smart card logon, expired 2027-01-") && !text.contains("Jan"))
        #expect(AppModel.describe(certificate, key: nil, now: now).hasPrefix("smart card logon"))
        #expect(AppModel.signatureKind(.installedBySystem) == "installed by the system")
        #expect(CardCertificate.keyType(described: "RSA2048.PublicKey") == "RSA 2048")
        #expect(CardCertificate.keyType(described: "P384.PublicKey") == "EC 384")
        #expect(CardCertificate.keyType(described: "Ed25519.PublicKey") == nil)
    }

    /// The module and the card travel from the check process with the state and the reader.
    @Test func moduleInfoRoundTrip() throws {
        let info = PKCS11ModuleInfo(
            module: "Example – PKCS#11, 2.20", token: "Example – Card 1, hardware 1.0, firmware 2.1")
        let result = PKCS11ProbeResult(state: .ready, reader: "Example Reader", info: info)
        #expect(PKCS11ProbeResult(encoded: result.encoded) == result)
        // An older check without them, and one without a card.
        #expect(try #require(PKCS11ProbeResult(encoded: "0 1\nExample Reader")).info == nil)
        let noCard = try #require(PKCS11ProbeResult(encoded: "0 0\n\nExample – PKCS#11, 2.20\n"))
        #expect(noCard.info == PKCS11ModuleInfo(module: "Example – PKCS#11, 2.20", token: ""))
        #expect(PKCS11ModuleInfo(module: "A\u{7}B ", token: "").module == "AB")
        #expect(PKCS11ModuleInfo.describe("", "Card", ["firmware 1.0"]) == "Card, firmware 1.0")
    }
}
