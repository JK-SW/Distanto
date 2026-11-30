#if os(Linux)
    import Crypto
    import Foundation
    import SwiftASN1
    import Testing
    import X509

    @testable import DistantoKit

    final class Logged: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [LogLine] = []
        var lines: [LogLine] { lock.withLock { stored } }
        func append(_ line: LogLine) { lock.withLock { stored.append(line) } }
    }

    /// The card's certificates on Linux, read from their DER form (macOS asks the keychain).
    struct CardCertificateDERTests {
        static func certificate(
            name: String, logon: Bool, authority: Bool = false, from start: Date, to end: Date
        ) throws -> Data {
            let key = P256.Signing.PrivateKey()
            let subject = try DistinguishedName {
                CountryName("CZ")
                CommonName(name)
            }
            var usages = [ExtendedKeyUsage.Usage.clientAuth]
            if logon { usages.append(.init(oid: [1, 3, 6, 1, 4, 1, 311, 20, 2, 2])) }
            let certificate = try Certificate(
                version: .v3, serialNumber: .init(), publicKey: .init(key.publicKey), notValidBefore: start,
                notValidAfter: end, issuer: subject, subject: subject, signatureAlgorithm: .ecdsaWithSHA256,
                extensions: try Certificate.Extensions {
                    try ExtendedKeyUsage(usages)
                    if authority { BasicConstraints.isCertificateAuthority(maxPathLength: nil) }
                },
                issuerPrivateKey: .init(key))
            var serializer = DER.Serializer()
            try serializer.serialize(certificate)
            return Data(serializer.serializedBytes)
        }

        @Test func readsTheHolderTheValidityAndTheUse() throws {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            let end = start.addingTimeInterval(365 * 24 * 3600)
            let der = try Self.certificate(name: "Jan Example", logon: true, from: start, to: end)
            let certificate = try #require(CardCertificate(der: der, slot: 7))
            #expect(certificate.holderName == "Jan Example" && certificate.tokenID == "pkcs11:slot-7")
            #expect(certificate.isLogon && certificate.der == der)
            #expect(certificate.notBefore == start && certificate.notAfter == end)
            #expect(certificate.sha1 == Insecure.SHA1.hash(data: der).lowercaseHex)

            let signingDER = try Self.certificate(name: "Jan Example", logon: false, from: start, to: end)
            let signing = try #require(CardCertificate(der: signingDER, slot: 0))
            #expect(!signing.isLogon && !signing.extendedKeyUsages.isEmpty)
        }

        /// The user's certificates also when the card shows no key before logging in, never an
        /// authority's without a key; each once; what cannot be read is logged without its contents.
        @Test func listsTheCertificatesToSignInWith() throws {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            let end = start.addingTimeInterval(365 * 24 * 3600)
            let user = try Self.certificate(name: "Jan Example", logon: true, from: start, to: end)
            let hidden = try Self.certificate(name: "Jan Example 2", logon: true, from: start, to: end)
            let authority = try Self.certificate(
                name: "Example CA", logon: false, authority: true, from: start, to: end)
            let reading = PKCS11CardReading(
                result: .init(state: .ready),
                certificates: [
                    .init(der: user, slot: 1, hasKey: true), .init(der: hidden, slot: 1, hasKey: false),
                    .init(der: authority, slot: 1, hasKey: false), .init(der: user, slot: 2, hasKey: true),
                    .init(der: Data([0x30, 0x03, 0x02, 0x01, 0x05]), slot: 1, hasKey: true),
                ],
                certificatesCutOff: true)
            let logged = Logged()
            let listed = reading.cardCertificates(logger: AppLogger { _, line in logged.append(line) })
            #expect(listed.map(\.holderName) == ["Jan Example", "Jan Example 2"])
            #expect(listed.map(\.tokenID) == ["pkcs11:slot-1", "pkcs11:slot-1"])
            let lines = logged.lines
            #expect(lines.count == 2 && lines.contains { $0.rendered().contains("in slot 1 cannot be read") })
            // An authority's certificate with a key on the card is listed (it is the card's own).
            let own = PKCS11CardReading(
                result: .init(state: .ready), certificates: [.init(der: authority, slot: 1, hasKey: true)])
            #expect(own.cardCertificates(logger: .none).count == 1)
        }

        @Test func ignoresWhatIsNotACertificate() {
            #expect(CardCertificate(der: Data([0x30, 0x03, 1, 2, 3]), slot: 0) == nil)
        }

        /// Names with diacritics in the encodings swift-certificates does not turn into text itself.
        @Test(arguments: [
            (
                "BMPString",
                try ASN1Any(erasing: ASN1BMPString(contentBytes: Self.bytes("Jiří Příklad", .utf16BigEndian)))
            ),
            (
                "UniversalString",
                try ASN1Any(erasing: ASN1UniversalString(contentBytes: Self.bytes("Jiří Příklad", .utf32BigEndian)))
            ),
            (
                "TeletexString",
                try ASN1Any(erasing: ASN1TeletexString(contentBytes: Self.bytes("Jirí Ríklad", .isoLatin1)))
            ),
        ])
        func readsTheNameInOlderEncodings(_ encoding: String, _ name: ASN1Any) throws {
            let value = RelativeDistinguishedName.Attribute.Value(asn1Any: name)
            let expected = encoding == "TeletexString" ? "Jirí Ríklad" : "Jiří Příklad"
            #expect(CardCertificate.text(of: value) == expected, "\(encoding)")
            #expect(CardCertificate.text(of: .init(utf8String: "Jan Example")) == "Jan Example")
        }

        static func bytes(_ text: String, _ encoding: String.Encoding) -> ArraySlice<UInt8> {
            ArraySlice(text.data(using: encoding) ?? Data())
        }
    }
#endif
