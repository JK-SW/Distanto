import Foundation
import Testing

@testable import DistantoKit

#if canImport(Security)
    import Security
#else
    import CCurl
#endif

struct GatewayCheckTests {
    #if canImport(Security)
        @Test func classifiesErrors() {
            #expect(GatewayCheckResult(error: nil) == .trusted)
            #expect(GatewayCheckResult(error: URLError(.serverCertificateUntrusted)) == .untrusted)
            #expect(GatewayCheckResult(error: URLError(.serverCertificateHasUnknownRoot)) == .untrusted)
            #expect(GatewayCheckResult(error: URLError(.cannotFindHost)) == .unreachable)
            #expect(GatewayCheckResult(error: URLError(.timedOut)) == .unknown)
            #expect(GatewayCheckResult(error: CocoaError(.fileNoSuchFile)) == .unknown)
            #expect(GatewayCheckResult(error: URLError(.unknown)) == .unknown)
        }

        /// Inconclusive outcomes let the client decide instead of blocking a working gateway.
        @Test func inconclusiveErrorsDoNotBlock() {
            // The gateway was reached and closed the connection.
            #expect(GatewayCheckResult(error: URLError(.networkConnectionLost)) == .unknown)
            // TLS negotiation failed (e.g. Apple's TLS requirements), not necessarily the certificate.
            #expect(GatewayCheckResult(error: URLError(.secureConnectionFailed)) == .unknown)
            #expect(
                GatewayCheckResult(
                    error: URLError(.secureConnectionFailed, userInfo: ["_kCFStreamErrorCodeKey": Int(errSSLProtocol)]))
                    == .unknown)
        }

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
    #else
        /// Only a refused certificate or a gateway that cannot be reached blocks.
        @Test func classifiesCurlResults() {
            #expect(GatewayCheckResult(curlCode: CURLE_OK) == .trusted)
            #expect(GatewayCheckResult(curlCode: CURLE_PEER_FAILED_VERIFICATION) == .untrusted)
            #expect(GatewayCheckResult(curlCode: CURLE_SSL_INVALIDCERTSTATUS) == .untrusted)
            #expect(GatewayCheckResult(curlCode: CURLE_COULDNT_RESOLVE_HOST) == .unreachable)
            #expect(GatewayCheckResult(curlCode: CURLE_COULDNT_CONNECT) == .unreachable)
            #expect(GatewayCheckResult(curlCode: CURLE_OPERATION_TIMEDOUT) == .unknown)
            #expect(GatewayCheckResult(curlCode: CURLE_SSL_CONNECT_ERROR) == .unknown)
            #expect(GatewayCheckResult(curlCode: CURLE_GOT_NOTHING) == .unknown)
            #expect(GatewayCheckResult(curlCode: CURLE_COULDNT_RESOLVE_PROXY) == .unknown)
        }
    #endif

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

    /// A cancelled check ends at once, not at its timeout.
    @Test func aCancelledCheckEnds() async throws {
        try await withTCPListener { port in
            let url = try #require(URL(string: "https://127.0.0.1:\(port)/"))
            let clock = ContinuousClock()
            let started = clock.now
            let check = Task { await GatewayCheckResult.probe(url, timeout: .seconds(60)) }
            try await Task.sleep(for: .milliseconds(500))
            check.cancel()
            #expect(await check.value == .unknown)
            #expect(clock.now - started < .seconds(10))
        }
    }

    /// A real redirect to another host (one that never answers): the gateway's answer counts, the
    /// other host is never asked. Followed, the check would end inconclusive at its timeout.
    @Test func aRedirectIsTheGatewaysAnswer() async throws {
        let redirect =
            "HTTP/1.1 302 Found\r\nLocation: http://192.0.2.1/\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        try await withHTTPServer(answering: Array(redirect.utf8)) { url in
            #expect(await GatewayCheckResult.probe(url) == .trusted)
        }
    }

    #if canImport(Security)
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
    #endif

    @Test func probeURL() throws {
        #expect(
            GatewayCheckResult.url(for: try HostAddress(parsing: "rdg.example.com"))?.absoluteString
                == "https://rdg.example.com/")
        #expect(
            GatewayCheckResult.url(for: try HostAddress(parsing: "[2001:db8::1]:8443"))?.absoluteString
                == "https://[2001:db8::1]:8443/")
    }
}
