#if os(Linux)
    import Crypto
    #if canImport(Glibc)
        import Glibc
    #endif
    import Foundation
    import SwiftASN1
    import Testing
    @_spi(CMS) import X509

    @testable import DistantoKit

    /// The card certificate's root CA on Linux: the chain built from the issuers' addresses (AIA)
    /// and the system's certification authorities, used only when the card certificate verifies.
    struct PKINITAnchorLinuxTests {
        struct Issued {
            let key: P256.Signing.PrivateKey
            let certificate: X509.Certificate
            var der: Data { PKINITAnchor.der(of: certificate) ?? Data() }
        }

        static let now = Date()

        static func issue(
            _ name: String, by issuer: Issued?, authority: Bool, issuerAddress: String? = nil,
            notAfter: Date = now.addingTimeInterval(365 * 86_400), key: P256.Signing.PrivateKey = .init(),
            criticalPolicies: Bool = false
        ) throws -> Issued {
            let subject = try DistinguishedName { CommonName(name) }
            let extensions = try Certificate.Extensions {
                Critical(
                    authority
                        ? BasicConstraints.isCertificateAuthority(maxPathLength: nil)
                        : BasicConstraints.notCertificateAuthority)
                if authority { KeyUsage(keyCertSign: true) } else { KeyUsage(digitalSignature: true) }
                if criticalPolicies {
                    // certificatePolicies (a policy 1.2.3), critical as some smart card PKIs mark it.
                    Certificate.Extension(
                        oid: [2, 5, 29, 32], critical: true, value: [0x30, 0x06, 0x30, 0x04, 0x06, 0x02, 0x2A, 0x03])
                }
                if let issuerAddress {
                    AuthorityInformationAccess([
                        .init(method: .issuingCA, location: .uniformResourceIdentifier(issuerAddress))
                    ])
                }
            }
            let certificate = try Certificate(
                version: .v3, serialNumber: .init(), publicKey: .init(key.publicKey),
                notValidBefore: now.addingTimeInterval(-86_400), notValidAfter: notAfter,
                issuer: issuer?.certificate.subject ?? subject, subject: subject,
                signatureAlgorithm: .ecdsaWithSHA256, extensions: extensions,
                issuerPrivateKey: .init(issuer?.key ?? key))
            return Issued(key: key, certificate: certificate)
        }

        /// Root → issuing CA → card, each naming where its issuer can be downloaded.
        struct Chain {
            let root: Issued
            let issuing: Issued
            let card: Issued
        }

        static func chain(cardNotAfter: Date = now.addingTimeInterval(365 * 86_400)) throws -> Chain {
            let root = try issue("Example Root CA", by: nil, authority: true)
            let issuing = try issue(
                "Example Issuing CA", by: root, authority: true, issuerAddress: "http://pki.example.com/root.crt")
            let card = try issue(
                "Jan Novák", by: issuing, authority: false,
                issuerAddress: "http://pki.example.com/issuing.crt", notAfter: cardNotAfter)
            return Chain(root: root, issuing: issuing, card: card)
        }

        static func find(
            _ card: Issued, downloads: [String: Data], systemRoots: [X509.Certificate] = []
        ) async -> Data? {
            await PKINITAnchor.findRoot(
                of: card.der, fetch: { downloads[$0.absoluteString] }, systemRoots: { systemRoots })
        }

        static func pem(_ issued: Issued) -> Data {
            Data(PKINITAnchor.pem(issued.der).utf8)
        }

        @Test func findsTheRootThroughTheIssuersAddresses() async throws {
            let chain = try Self.chain()
            let (root, issuing, card) = (chain.root, chain.issuing, chain.card)
            let downloads = [
                "http://pki.example.com/issuing.crt": issuing.der, "http://pki.example.com/root.crt": Self.pem(root),
            ]
            #expect(await Self.find(card, downloads: downloads) == root.der)
        }

        /// A root that cannot be downloaded may be one of the system's.
        @Test func findsTheRootAmongTheSystemsAuthorities() async throws {
            let chain = try Self.chain()
            let (root, issuing, card) = (chain.root, chain.issuing, chain.card)
            let other = try Self.issue("Other Root CA", by: nil, authority: true)
            let downloads = ["http://pki.example.com/issuing.crt": issuing.der]
            #expect(await Self.find(card, downloads: downloads) == nil)
            #expect(
                await Self.find(card, downloads: downloads, systemRoots: [other.certificate, root.certificate])
                    == root.der)
        }

        /// A root with the right name but another key (e.g. served by someone on the way) does not
        /// verify the card certificate: no root.
        @Test func aRootThatDidNotIssueTheChainIsNotUsed() async throws {
            let chain = try Self.chain()
            let (issuing, card) = (chain.issuing, chain.card)
            let forged = try Self.issue("Example Root CA", by: nil, authority: true)
            let downloads = [
                "http://pki.example.com/issuing.crt": issuing.der, "http://pki.example.com/root.crt": forged.der,
            ]
            #expect(await Self.find(card, downloads: downloads) == nil)
        }

        /// An authority renewed with a new key keeps its name: the one whose key verifies is used,
        /// whichever comes first (in a download or among the system's).
        @Test func theIssuerIsTheOneWhoseKeyVerifies() async throws {
            let chain = try Self.chain()
            let renamed = try Self.issue("Example Root CA", by: nil, authority: true)
            let downloads = [
                "http://pki.example.com/issuing.crt": chain.issuing.der,
                "http://pki.example.com/root.crt": Self.pem(renamed) + Self.pem(chain.root),
            ]
            #expect(await Self.find(chain.card, downloads: downloads) == chain.root.der)
            let issuingOnly = ["http://pki.example.com/issuing.crt": chain.issuing.der]
            #expect(
                await Self.find(
                    chain.card, downloads: issuingOnly, systemRoots: [renamed.certificate, chain.root.certificate])
                    == chain.root.der)
        }

        /// Issuers served as PKCS#7 (`.p7c`), as a file or a PEM block.
        @Test func readsPKCS7() throws {
            let chain = try Self.chain()
            let signed = try CMS.sign(
                Array("x".utf8), additionalIntermediateCertificates: [chain.root.certificate],
                certificate: chain.issuing.certificate, privateKey: .init(chain.issuing.key))
            let found = try #require(PKINITAnchor.certificates(in: Data(signed)))
            #expect(Set(found) == [chain.root.certificate, chain.issuing.certificate])
            let pem = PEMDocument(type: "PKCS7", derBytes: signed).pemString
            #expect(
                PKINITAnchor.certificates(in: Data(pem.utf8)).map(Set.init) == [
                    chain.root.certificate, chain.issuing.certificate,
                ])
        }

        /// A broken block in the system's bundle drops only itself.
        @Test func aBrokenPEMBlockIsSkipped() throws {
            let chain = try Self.chain()
            let broken = Data("-----BEGIN CERTIFICATE-----\nnot base64!\n-----END CERTIFICATE-----\n".utf8)
            #expect(
                PKINITAnchor.certificates(in: Self.pem(chain.root) + broken + Self.pem(chain.issuing))
                    == [chain.root.certificate, chain.issuing.certificate])
        }

        /// A download that is not a certificate's size stops (it is not kept in memory).
        @Test func downloadsAreLimited() async throws {
            let small = Data(repeating: 1, count: 1000)
            #expect(
                await Self.served("HTTP/1.1 200 OK\r\nContent-Length: 1000\r\nConnection: close\r\n\r\n", small)
                    == small)
            let large = Data(repeating: 1, count: PKINITAnchor.maximumDownload + 1)
            #expect(await Self.served("HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n", large) == nil)
            #expect(
                await Self.served("HTTP/1.1 200 OK\r\nContent-Length: 999999999\r\nConnection: close\r\n\r\n", small)
                    == nil)
            #expect(
                await Self.served("HTTP/1.1 404 Not Found\r\nContent-Length: 1000\r\nConnection: close\r\n\r\n", small)
                    == nil)
        }

        /// Downloads from a one-request HTTP server on 127.0.0.1 answering with `head` and `body`.
        static func served(_ head: String, _ body: Data) async -> Data? {
            let listener = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
            guard listener >= 0 else { return nil }
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let bound = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(listener, $0, length) == 0 && listen(listener, 1) == 0
                        && getsockname(listener, $0, &length) == 0
                }
            }
            guard bound else {
                close(listener)
                return nil
            }
            let response = Array(head.utf8) + Array(body)
            let server = Thread {
                let connection = accept(listener, nil, nil)
                guard connection >= 0 else { return }
                var request = [UInt8](repeating: 0, count: 4096)
                _ = recv(connection, &request, request.count, 0)
                _ = response.withUnsafeBytes { send(connection, $0.baseAddress, $0.count, Int32(MSG_NOSIGNAL)) }
                close(connection)
            }
            server.start()
            defer { close(listener) }
            let url = URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/issuer.crt")
            guard let url else { return nil }
            return await PKINITAnchor.download(url)
        }

        /// Critical extensions of the card's PKI (policies) do not stop the chain (as on macOS).
        @Test func criticalPoliciesAreAccepted() async throws {
            let chain = try Self.chain()
            let card = try Self.issue(
                "Jan Novák", by: chain.issuing, authority: false, issuerAddress: "http://pki.example.com/issuing.crt",
                criticalPolicies: true)
            let downloads = [
                "http://pki.example.com/issuing.crt": chain.issuing.der,
                "http://pki.example.com/root.crt": chain.root.der,
            ]
            #expect(await Self.find(card, downloads: downloads) == chain.root.der)
        }

        @Test func anExpiredCardCertificateHasNoRoot() async throws {
            let chain = try Self.chain(cardNotAfter: Self.now.addingTimeInterval(-3600))
            let (root, issuing, card) = (chain.root, chain.issuing, chain.card)
            let downloads = [
                "http://pki.example.com/issuing.crt": issuing.der, "http://pki.example.com/root.crt": root.der,
            ]
            #expect(await Self.find(card, downloads: downloads) == nil)
        }

        /// A self-signed card certificate is no chain (as on macOS: a root needs one below it).
        @Test func aSelfSignedCertificateHasNoRoot() async throws {
            let alone = try Self.issue("Jan Novák", by: nil, authority: false)
            #expect(await Self.find(alone, downloads: [:], systemRoots: [alone.certificate]) == nil)
        }

        @Test func onlyWebAddressesAreDownloaded() throws {
            let root = try Self.issue("Example Root CA", by: nil, authority: true)
            let ldap = try Self.issue(
                "Jan Novák", by: root, authority: false, issuerAddress: "ldap:///CN=Example%20Root%20CA,DC=example")
            #expect(PKINITAnchor.issuerURLs(of: ldap.certificate).isEmpty)
            let web = try Self.issue(
                "Jan Novák", by: root, authority: false, issuerAddress: "http://pki.example.com/root.crt")
            #expect(
                PKINITAnchor.issuerURLs(of: web.certificate).map(\.absoluteString) == [
                    "http://pki.example.com/root.crt"
                ])
        }

        /// A download or file in PEM may hold several certificates; anything else holds none.
        @Test func readsDERAndPEM() throws {
            let chain = try Self.chain()
            let (root, issuing) = (chain.root, chain.issuing)
            #expect(PKINITAnchor.certificates(in: root.der) == [root.certificate])
            #expect(
                PKINITAnchor.certificates(in: Self.pem(root) + Self.pem(issuing))
                    == [root.certificate, issuing.certificate])
            #expect(PKINITAnchor.certificates(in: Data("<html>not found</html>".utf8))?.isEmpty ?? true)
        }
    }
#endif
