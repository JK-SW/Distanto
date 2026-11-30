import Foundation
import Testing

@testable import DistantoKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(Security)
    import Security
#endif

struct GatewayCheckTests {
    @Test func classifiesErrors() {
        #expect(GatewayCheckResult(error: nil) == .trusted)
        #expect(GatewayCheckResult(error: URLError(.serverCertificateUntrusted)) == .untrusted)
        #expect(GatewayCheckResult(error: URLError(.serverCertificateHasUnknownRoot)) == .untrusted)
        #expect(GatewayCheckResult(error: URLError(.cannotFindHost)) == .unreachable)
        #expect(GatewayCheckResult(error: URLError(.timedOut)) == .unknown)
        #expect(GatewayCheckResult(error: CocoaError(.fileNoSuchFile)) == .unknown)
    }

    /// Inconclusive outcomes let the client decide instead of blocking a working gateway.
    @Test func inconclusiveErrorsDoNotBlock() {
        // The gateway was reached and closed the connection.
        #expect(GatewayCheckResult(error: URLError(.networkConnectionLost)) == .unknown)
        // TLS negotiation failed (e.g. Apple's TLS requirements), not necessarily the certificate.
        #expect(GatewayCheckResult(error: URLError(.secureConnectionFailed)) == .unknown)
        #if canImport(Security)
            #expect(
                GatewayCheckResult(
                    error: URLError(.secureConnectionFailed, userInfo: ["_kCFStreamErrorCodeKey": Int(errSSLProtocol)]))
                    == .unknown)
        #endif
    }

    #if canImport(Security)
        /// A generic TLS failure with a certificate reason (e.g. revoked, unknown root) still blocks.
        @Test(arguments: [errSSLXCertChainInvalid, errSSLUnknownRootCert, errSSLCertExpired, errSSLHostNameMismatch])
        func certificateReasonsOfATLSFailureBlock(_ code: OSStatus) {
            let stream = URLError(.secureConnectionFailed, userInfo: ["_kCFStreamErrorCodeKey": Int(code)])
            #expect(GatewayCheckResult(error: stream) == .untrusted)
            let underlying = URLError(
                .secureConnectionFailed,
                userInfo: [NSUnderlyingErrorKey: NSError(domain: NSOSStatusErrorDomain, code: Int(code))])
            #expect(GatewayCheckResult(error: underlying) == .untrusted)
            // As CFNetwork reports it: the underlying error is -1200 too and carries the TLS code.
            let nested = URLError(
                .secureConnectionFailed,
                userInfo: [
                    NSUnderlyingErrorKey: NSError(
                        domain: kCFErrorDomainCFNetwork as String, code: -1200,
                        userInfo: ["_kCFStreamErrorCodeKey": Int(code)])
                ])
            #expect(GatewayCheckResult(error: nested) == .untrusted)
        }
    #endif

    /// curl (URLSession on Linux) says only in its message that the server's certificate was refused.
    @Test func curlCertificateMessagesBlock() {
        for message in [
            "SSL certificate problem: self-signed certificate", "SSL certificate problem: certificate has expired",
            "SSL: no alternative certificate subject name matches target host name 'rdg.example.com'",
            "SSL certificate problem: self-signed certificate in certificate chain",
            "server certificate verification failed. CAfile: /etc/ssl/certs/ca-certificates.crt CRLfile: none",
            "SSL peer certificate or SSH remote key was not OK",
            "server verification failed: certificate has expired. (CAfile: /etc/ssl/certs/ca-certificates.crt)",
            "OpenSSL SSL_connect: error:0A000086:SSL routines::certificate verify failed",
        ] {
            #expect(GatewayCheckResult.isCurlCertificateFailure(message))
        }
        #expect(!GatewayCheckResult.isCurlCertificateFailure("OpenSSL SSL_connect: SSL_ERROR_SYSCALL"))
        #expect(!GatewayCheckResult.isCurlCertificateFailure(nil))
        #if canImport(Security)
            // On macOS an unknown error is no TLS failure, whatever it carries.
            let unknown = URLError(.unknown, userInfo: ["_kCFStreamErrorCodeKey": Int(errSSLBadCert)])
            #expect(GatewayCheckResult(error: unknown) == .unknown)
        #else
            let refused = URLError(.unknown, userInfo: [NSLocalizedDescriptionKey: "SSL certificate problem: x"])
            #expect(GatewayCheckResult(error: refused) == .untrusted)
            #expect(GatewayCheckResult(error: URLError(.unknown)) == .unknown)
        #endif
    }

    /// A gateway that accepts the connection and never answers: the check ends after its timeout
    /// (the client then decides), not after the system's.
    @Test func aSilentGatewayIsInconclusiveAfterTheTimeout() async throws {
        try await withTCPListener { port in
            let clock = ContinuousClock()
            let started = clock.now
            let url = try #require(URL(string: "https://127.0.0.1:\(port)/"))
            #expect(await GatewayCheckResult.probe(url, timeout: .seconds(1)) == .unknown)
            #expect(clock.now - started < .seconds(10))
        }
    }

    /// A real redirect to another host (one that never answers): the gateway's answer counts, the
    /// other host is never asked (Foundation on Linux asks the session's delegate too).
    @Test func aRedirectIsTheGatewaysAnswer() async throws {
        let redirect =
            "HTTP/1.1 302 Found\r\nLocation: http://192.0.2.1/\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        try await withHTTPServer(answering: Array(redirect.utf8)) { url in
            let clock = ContinuousClock()
            let started = clock.now
            #expect(await GatewayCheckResult.probe(url, timeout: .seconds(5)) == .trusted)
            #expect(clock.now - started < .seconds(3))
        }
    }

    @Test func redirectsAreNotFollowed() async throws {
        let url = try #require(URL(string: "https://rdg.example.com/"))
        let target = try #require(URL(string: "https://portal.example.com/"))
        let response = try #require(
            HTTPURLResponse(
                url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": target.absoluteString]))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let next = await withCheckedContinuation { continuation in
            RedirectBlocker().urlSession(
                session, task: session.dataTask(with: url), willPerformHTTPRedirection: response,
                newRequest: URLRequest(url: target)
            ) { continuation.resume(returning: $0) }
        }
        #expect(next == nil)
    }

    @Test func probeURL() throws {
        #expect(
            GatewayCheckResult.url(for: try HostAddress(parsing: "rdg.example.com"))?.absoluteString
                == "https://rdg.example.com/")
        #expect(
            GatewayCheckResult.url(for: try HostAddress(parsing: "[2001:db8::1]:8443"))?.absoluteString
                == "https://[2001:db8::1]:8443/")
    }
}
