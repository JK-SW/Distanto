#if os(Linux)
    public import Foundation
    import FoundationNetworking
    import SwiftASN1
    import X509

    /// Linux has no system service that builds a certificate's chain (SecTrust on macOS): the chain
    /// is built here, as there, from the issuers the certificates name (AIA, downloaded), then from
    /// the system's certification authorities. The root counts only when the card certificate
    /// verifies up to it (signatures, validity, constraints). Why unauthenticated downloads are
    /// harmless: `PKINITAnchor`.
    extension PKINITAnchor {
        /// Certificates in a chain at most (the card certificate, intermediates, the root).
        static let maximumChainLength = 6
        /// A certification authority's certificate is a few kilobytes; more is not one.
        static let maximumDownload = 256 * 1024

        public static func root(of certificate: Data, timeout: Duration = .seconds(10)) async -> Data? {
            await withTimeout(
                timeout, fallback: nil,
                cancelling: { await findRoot(of: certificate, fetch: download, systemRoots: systemRoots) })
        }

        /// - Parameters:
        ///   - fetch: downloads an issuer's certificate (`nil`: not available).
        ///   - systemRoots: the system's certification authorities (looked at when no download helps).
        static func findRoot(
            of der: Data, fetch: @Sendable (URL) async -> Data?, systemRoots: () -> [X509.Certificate]
        ) async -> Data? {
            guard let leaf = try? X509.Certificate(derEncoded: Array(der)) else { return nil }
            var chain = [leaf]
            var system: [X509.Certificate]?
            var root: X509.Certificate?
            while let tip = chain.last, chain.count <= maximumChainLength, !Task.isCancelled {
                // Self-signed: the root. Only the same name (a key rollover: the old key signs the new
                // one) is not, its issuer is looked for further.
                if issues(tip, tip) {
                    root = tip
                    break
                }
                var issuer: X509.Certificate?
                for url in issuerURLs(of: tip) where issuer == nil && !Task.isCancelled {
                    issuer = self.issuer(of: tip, among: await fetch(url).flatMap(certificates(in:)) ?? [])
                }
                if issuer == nil, !Task.isCancelled {
                    if system == nil { system = systemRoots() }
                    issuer = self.issuer(of: tip, among: system ?? [])
                }
                guard let issuer, !chain.contains(issuer) else { return nil }
                chain.append(issuer)
            }
            guard chain.count >= 2, let root,
                await verifies(leaf, intermediates: chain.dropFirst().dropLast(), root: root)
            else { return nil }
            return Self.der(of: root)
        }

        /// `certificate` verifies up to `root` and only to it, today.
        static func verifies(
            _ certificate: X509.Certificate, intermediates: some Sequence<X509.Certificate>, root: X509.Certificate
        ) async -> Bool {
            var verifier = Verifier(rootCertificates: CertificateStore([root])) {
                RFC5280Policy()  // valid now
                CriticalExtensionsChecked()
            }
            let result = await verifier.validate(leaf: certificate, intermediates: CertificateStore(intermediates))
            if case .validCertificate = result { return true }
            return false
        }

        static func der(of certificate: X509.Certificate) -> Data? {
            var serializer = DER.Serializer()
            guard (try? serializer.serialize(certificate)) != nil else { return nil }
            return Data(serializer.serializedBytes)
        }

        /// The one of `candidates` that issued `certificate` (a renewed authority keeps its name with
        /// a new key; either may come first).
        private static func issuer(
            of certificate: X509.Certificate, among candidates: [X509.Certificate]
        ) -> X509.Certificate? {
            candidates.first { issues($0, certificate) }
        }

        /// `issuer` has the name `certificate` names as its issuer and its key verifies the signature.
        private static func issues(_ issuer: X509.Certificate, _ certificate: X509.Certificate) -> Bool {
            issuer.subject == certificate.issuer
                && issuer.publicKey.isValidSignature(certificate.signature, for: certificate)
        }

        /// Where the issuer's certificate can be downloaded (HTTP only: an LDAP address needs the domain).
        static func issuerURLs(of certificate: X509.Certificate) -> [URL] {
            guard let access = try? certificate.extensions.authorityInformationAccess else { return [] }
            return access.compactMap { description in
                guard description.method == .issuingCA,
                    case .uniformResourceIdentifier(let address) = description.location,
                    let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased())
                else { return nil }
                return url
            }
        }

        /// The certificates in a download or a file: DER, PKCS#7 (`.p7c`) or PEM (any number of blocks;
        /// a broken one is skipped).
        static func certificates(in data: Data) -> [X509.Certificate]? {
            let bytes = Array(data)
            if let certificate = try? X509.Certificate(derEncoded: bytes) { return [certificate] }
            if let bundle = pkcs7Certificates(bytes) { return bundle }
            guard let text = String(data: data, encoding: .utf8), text.contains("-----BEGIN ") else { return nil }
            return pemBlocks(in: text).flatMap { block -> [X509.Certificate] in
                guard let document = try? PEMDocument(pemString: block) else { return [] }
                switch document.discriminator {
                case "CERTIFICATE": return (try? X509.Certificate(pemDocument: document)).map { [$0] } ?? []
                case "PKCS7": return pkcs7Certificates(document.derBytes) ?? []
                default: return []
                }
            }
        }

        /// Each `-----BEGIN …-----` … `-----END …-----` block of a PEM text.
        static func pemBlocks(in text: String) -> [String] {
            var blocks: [String] = []
            var current: [Substring]?
            for line in text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
                let line = line.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("-----BEGIN ") {
                    current = [Substring(line)]
                } else if current != nil {
                    current?.append(Substring(line))
                    if line.hasPrefix("-----END ") {
                        blocks.append(current?.joined(separator: "\n") ?? "")
                        current = nil
                    }
                }
            }
            return blocks
        }

        /// PKCS#7 signed data (RFC 2315, as CMS in RFC 5652) holding certificates: ContentInfo with
        /// `signedData`, whose `certificates` [0] are the certificates (no signature to check).
        static func pkcs7Certificates(_ bytes: [UInt8]) -> [X509.Certificate]? {
            let signedData: ASN1ObjectIdentifier = [1, 2, 840, 113_549, 1, 7, 2]
            let explicitContent = ASN1Identifier(tagWithNumber: 0, tagClass: .contextSpecific)
            guard let root = try? DER.parse(bytes), case .constructed(let info) = root.content else { return nil }
            var parts = info.makeIterator()
            guard let type = parts.next(), (try? ASN1ObjectIdentifier(derEncoded: type)) == signedData,
                let wrapped = parts.next(), wrapped.identifier == explicitContent,
                case .constructed(let wrapping) = wrapped.content,
                let content = wrapping.first(where: { _ in true }), case .constructed(let fields) = content.content
            else { return nil }
            guard let certificates = fields.first(where: { $0.identifier == explicitContent }) else { return [] }
            guard case .constructed(let list) = certificates.content else { return nil }
            return list.compactMap { try? X509.Certificate(derEncoded: Array($0.encodedBytes)) }
        }

        /// The issuer's certificate, at most `maximumDownload` (the download stops once it is more).
        static func download(_ url: URL) async -> Data? {
            guard !Task.isCancelled else { return nil }
            let download = LimitedDownload(limit: maximumDownload)
            let session = URLSession(configuration: .ephemeral, delegate: download, delegateQueue: nil)
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            // The task exists before a cancellation can come: one made in an invalidated session stops
            // the process.
            let task = session.dataTask(with: request)
            task.resume()
            session.finishTasksAndInvalidate()
            return await withTaskCancellationHandler {
                await withCheckedContinuation { download.result.start($0) }
            } onCancel: {
                task.cancel()
            }
        }

        /// The system's bundle of certification authorities: Debian and Ubuntu, Fedora and RHEL,
        /// openSUSE, then OpenSSL's default (Alpine, Arch); `SSL_CERT_FILE` before them.
        static let systemBundles = [
            "/etc/ssl/certs/ca-certificates.crt", "/etc/pki/tls/certs/ca-bundle.crt", "/etc/ssl/ca-bundle.pem",
            "/etc/ssl/cert.pem",
        ]

        /// The system's certification authorities (`systemBundles`).
        private static func systemRoots() -> [X509.Certificate] {
            let configured = ProcessInfo.processInfo.environment["SSL_CERT_FILE"].map { [$0] } ?? []
            for path in configured + systemBundles {
                if let data = FileManager.default.contents(atPath: path), let found = certificates(in: data) {
                    return found
                }
            }
            return []
        }
    }

    /// What macOS checks a chain for too (`SecPolicyCreateBasicX509`): it accepts the critical
    /// extensions a smart card PKI may mark (policies, usages), which `RFC5280Policy` alone does not
    /// handle and so would refuse the chain.
    private struct CriticalExtensionsChecked: VerifierPolicy {
        let verifyingCriticalExtensions: [ASN1ObjectIdentifier] = [
            [2, 5, 29, 32],  // certificatePolicies
            [2, 5, 29, 33],  // policyMappings
            [2, 5, 29, 36],  // policyConstraints
            [2, 5, 29, 54],  // inhibitAnyPolicy
            ASN1ObjectIdentifier.X509ExtensionID.extendedKeyUsage,
            ASN1ObjectIdentifier.X509ExtensionID.subjectAlternativeName,
        ]

        func chainMeetsPolicyRequirements(chain _: UnverifiedCertificateChain) async -> PolicyEvaluationResult {
            .meetsPolicy
        }
    }

    /// Collects a download up to a limit (a certificate is small; more is cancelled, not kept).
    private final class LimitedDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let limit: Int
        private let lock = NSLock()
        private var data = Data()
        private var refused = false
        /// The data, or `nil` (refused, too large, failed or cancelled).
        let result = ResultLatch<Data?>()

        init(limit: Int) { self.limit = limit }

        func urlSession(
            _: URLSession, dataTask _: URLSessionDataTask, didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            let accepted =
                (response as? HTTPURLResponse)?.statusCode == 200 && response.expectedContentLength <= Int64(limit)
            if !accepted { lock.withLock { refused = true } }
            completionHandler(accepted ? .allow : .cancel)
        }

        func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive received: Data) {
            let tooLarge = lock.withLock {
                data.append(received)
                if data.count > limit { refused = true }
                return refused
            }
            if tooLarge { dataTask.cancel() }
        }

        func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError error: (any Error)?) {
            let data = lock.withLock { error == nil && !refused ? data : nil }
            result.finish(data)
        }
    }
#endif
