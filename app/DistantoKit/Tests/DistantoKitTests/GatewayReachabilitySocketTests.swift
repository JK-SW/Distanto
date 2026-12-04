import Foundation
import Testing

@testable import DistantoKit

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// A listening TCP socket on 127.0.0.1 (closed when done) and its port; it never answers.
func withTCPListener(_ body: (UInt16) async throws -> Void) async throws {
    #if canImport(Glibc)
        let descriptor = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
    #else
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
    #endif
    try #require(descriptor >= 0)
    defer { close(descriptor) }
    var address = sockaddr_in()
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let bound = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(descriptor, $0, length) == 0 && listen(descriptor, 4) == 0
                && getsockname(descriptor, $0, &length) == 0
        }
    }
    try #require(bound)
    try await body(UInt16(bigEndian: address.sin_port))
}

/// A one-request HTTP server on 127.0.0.1 that answers `response` (head and body) to the first
/// request, then closes; `body` gets its address.
func withHTTPServer<T>(answering response: [UInt8], _ body: (URL) async throws -> T) async throws -> T {
    #if canImport(Glibc)
        let listener = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
    #else
        let listener = socket(AF_INET, SOCK_STREAM, 0)
    #endif
    try #require(listener >= 0)
    defer { close(listener) }
    var address = sockaddr_in()
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let bound = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(listener, $0, length) == 0 && listen(listener, 1) == 0 && getsockname(listener, $0, &length) == 0
        }
    }
    try #require(bound)
    let server = Thread {
        let connection = accept(listener, nil, nil)
        guard connection >= 0 else { return }
        #if canImport(Glibc)
            let flags = Int32(MSG_NOSIGNAL)
        #else
            var noSignal: Int32 = 1
            setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
            let flags: Int32 = 0
        #endif
        var request = [UInt8](repeating: 0, count: 4096)
        _ = recv(connection, &request, request.count, 0)
        _ = response.withUnsafeBytes { send(connection, $0.baseAddress, $0.count, flags) }
        close(connection)
    }
    server.start()
    let url = try #require(URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/"))
    return try await body(url)
}

/// The probe through POSIX sockets (the one Linux uses; runs on macOS too).
struct GatewayReachabilitySocketTests {
    /// A generous timeout: the probe ends once connected, and a busy test machine (CI, all tests at
    /// once) may start its thread late.
    @Test func reachesAListeningPort() async throws {
        try await withTCPListener { port in
            #expect(
                await GatewayReachability.probeWithSockets(host: "127.0.0.1", port: port, timeout: .seconds(30))
                    == .reachable)
        }
    }

    /// An address that never answers (e.g. IPv6 dropped on the way) does not use up the time of
    /// another one that does (tried one after the other, it would take all 30 s and fail). Only
    /// where the silent address stays silent: without a route to it, it fails at once and proves
    /// nothing.
    @Test func anyAddressThatAnswersCounts() async throws {
        try await withTCPListener { port in
            let silent = GatewayReachability.endpoints(host: "192.0.2.1", port: 443)
            let answering = GatewayReachability.endpoints(host: "127.0.0.1", port: port)
            try #require(silent.count == 1 && answering.count == 1)
            let clock = ContinuousClock()
            let tried = clock.now
            #expect(!GatewayReachability.connectsToAny(silent, until: tried + .milliseconds(500)))
            guard clock.now - tried >= .milliseconds(450) else { return }  // no route: not silent here
            let started = clock.now
            #expect(GatewayReachability.connectsToAny(silent + answering, until: started + .seconds(30)))
            #expect(clock.now - started < .seconds(15))
        }
    }

    @Test func closedPortIsUnreachable() async {
        // Port 9 (discard) is not open on the test machines.
        #expect(
            await GatewayReachability.probeWithSockets(host: "127.0.0.1", port: 9, timeout: .seconds(1))
                == .unreachable)
    }

    @Test func unknownNameIsUnreachable() async {
        #expect(
            await GatewayReachability.probeWithSockets(host: "rdg.invalid", port: 443, timeout: .seconds(1))
                == .unreachable)
    }

    /// Fractions of a second count, and a host that never answers does not wait for the system's
    /// TCP timeout (over a minute).
    @Test func waitsForTheWholeTimeout() async {
        let clock = ContinuousClock()
        let started = clock.now
        // TEST-NET-1 (RFC 5737): never answers.
        #expect(
            await GatewayReachability.probeWithSockets(host: "192.0.2.1", port: 443, timeout: .milliseconds(600))
                == .unreachable)
        let elapsed = clock.now - started
        #expect(elapsed >= .milliseconds(550) && elapsed < .seconds(15))
    }

    /// A superseded check (the connection selected changed) ends at once.
    @Test func aCancelledProbeEndsAtOnce() async {
        let clock = ContinuousClock()
        let started = clock.now
        let probe = Task {
            await GatewayReachability.probeWithSockets(host: "192.0.2.1", port: 443, timeout: .seconds(30))
        }
        try? await Task.sleep(for: .milliseconds(200))
        probe.cancel()
        #expect(await probe.value == .unreachable)
        #expect(clock.now - started < .seconds(10))
    }
}
