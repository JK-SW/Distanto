public import Foundation

#if canImport(FoundationNetworking)
    public import FoundationNetworking
#endif
#if canImport(Security)
    import Security
#endif

/// Result of checking the gateway's HTTPS endpoint with the system's trust evaluation (keychain,
/// revocation, Apple policy) before the RDP client is started.
///
/// Only a clear answer blocks the connection. Anything inconclusive (a timeout, a dropped
/// connection, a TLS negotiation the system refuses) lets the client decide with its own checks.
/// This is a deliberate trade-off: an attacker who can delay the request also skips the revocation
/// check, but a slow or unusual gateway is never blocked for nothing. The client trusts only public
/// certification authorities, not the keychain (see `SessionFailure.gatewayCertificateNotPublic`).
public enum GatewayCheckResult: Equatable, Sendable {
    case trusted
    case untrusted
    case unreachable
    /// Inconclusive (e.g. timeout of an overloaded gateway); the RDP client decides.
    case unknown

    /// Classifies the outcome of an HTTPS request: any HTTP response means TLS was trusted.
    public init(error: (any Error)?) {
        guard let error else {
            self = .trusted
            return
        }
        let urlError = error as? URLError
        if urlError?.code == .secureConnectionFailed || (Self.tlsFailuresAreUnknown && urlError?.code == .unknown),
            Self.isCertificateFailure(urlError)
        {
            self = .untrusted
            return
        }
        switch urlError?.code {
        case .serverCertificateUntrusted?, .serverCertificateHasBadDate?, .serverCertificateHasUnknownRoot?,
            .serverCertificateNotYetValid?, .clientCertificateRejected?:
            self = .untrusted
        case .cannotFindHost?, .cannotConnectToHost?, .dnsLookupFailed?, .notConnectedToInternet?:
            self = .unreachable
        // `secureConnectionFailed` without a certificate reason (above): TLS negotiation failed (e.g.
        // the gateway does not meet Apple's TLS requirements, which the client does not have).
        // `networkConnectionLost`: the gateway was reached and closed the connection.
        default:
            self = .unknown
        }
    }

    #if canImport(Security)
        /// TLS errors about the server's certificate (Secure Transport codes in the URL error).
        static let certificateFailures: Set<Int> = Set(
            [
                errSSLXCertChainInvalid, errSSLBadCert, errSSLUnknownRootCert, errSSLNoRootCert, errSSLCertExpired,
                errSSLCertNotYetValid, errSSLHostNameMismatch, errSSLATSCertificateTrustViolation,
                errSSLBadCertificateStatusResponse,
            ].map(Int.init))

        /// A generic TLS failure whose Secure Transport code says the server's certificate was refused.
        /// The code is in the URL error or in its underlying (CFNetwork) error. Codes about an alert from
        /// the server (`errSSLPeer…`) concern a client certificate and are not included.
        static func isCertificateFailure(_ error: URLError?) -> Bool {
            guard let error else { return false }
            let streamCode = "_kCFStreamErrorCodeKey"
            let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
            let codes = [
                error.userInfo[streamCode] as? Int,
                underlying?.userInfo[streamCode] as? Int,
                underlying?.code,
            ]
            return codes.contains { $0.map(certificateFailures.contains) ?? false }
        }
    #else
        /// Without Secure Transport (Linux: curl) every TLS failure has the generic code; curl's
        /// message tells a refused server certificate.
        static func isCertificateFailure(_ error: URLError?) -> Bool {
            isCurlCertificateFailure(error?.userInfo[NSLocalizedDescriptionKey] as? String)
        }
    #endif

    /// Foundation on Linux (curl) reports every TLS failure as an unknown error.
    #if canImport(FoundationNetworking)
        static let tlsFailuresAreUnknown = true
    #else
        static let tlsFailuresAreUnknown = false
    #endif

    /// curl's messages about the server's certificate (not trusted, expired, not for this host):
    /// with OpenSSL (Debian, Ubuntu, Fedora), with GnuTLS, and curl's own for the error code.
    static let curlCertificateFailures = [
        "SSL certificate problem:", "SSL: no alternative certificate subject name",
        "SSL: certificate subject name", "SSL certificate verify result:",
        "server certificate verification failed", "server verification failed", "certificate verify failed",
        "SSL peer certificate or SSH remote key was not OK",
    ]

    static func isCurlCertificateFailure(_ message: String?) -> Bool {
        guard let message else { return false }
        // Anywhere in the message: curl puts the TLS library's words after its own.
        return curlCertificateFailures.contains { message.contains($0) }
    }

    /// Checks a gateway: name lookup, connection to its HTTPS port and certificate trust. A gateway
    /// often does not answer ping, so this is what tells whether Distanto can reach it.
    ///
    /// `timeout` between two answers; on Linux also in all, since there it does not limit making the
    /// connection (a minute, while connecting waits).
    public static func probe(_ url: URL, timeout: Duration = .seconds(15)) async -> GatewayCheckResult {
        #if canImport(FoundationNetworking)
            await withTimeout(timeout, fallback: .unknown, cancelling: { await request(url, timeout: timeout) })
        #else
            await request(url, timeout: timeout)
        #endif
    }

    private static func request(_ url: URL, timeout: Duration) async -> GatewayCheckResult {
        var request = URLRequest(
            url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout.timeInterval)
        request.httpMethod = "HEAD"
        // A redirect (e.g. to a sign-in portal on another host) is the gateway's answer: following
        // it would blame the gateway for the other host's errors.
        let session = URLSession(configuration: .ephemeral, delegate: RedirectBlocker(), delegateQueue: nil)
        // The task exists before a cancellation can come (a task made in an invalidated session stops
        // the process on Linux), and a cancellation stops it (Linux does not stop `data(for:)`).
        let result = ResultLatch<GatewayCheckResult>()
        let task = session.dataTask(with: request) { _, _, error in result.finish(GatewayCheckResult(error: error)) }
        task.resume()
        session.finishTasksAndInvalidate()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { result.start($0) }
        } onCancel: {
            task.cancel()
        }
    }

    /// URL probed for a gateway (the RD Gateway answers HTTPS on the root path).
    public static func url(for gateway: HostAddress) -> URL? {
        URL(string: "https://\(gateway.description)/")
    }
}

/// Keeps a request from following redirects: the redirect response itself is the result.
final class RedirectBlocker: NSObject, URLSessionTaskDelegate, Sendable {
    // With a completion handler: Foundation on Linux never calls the async variant (and follows).
    func urlSession(
        _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
