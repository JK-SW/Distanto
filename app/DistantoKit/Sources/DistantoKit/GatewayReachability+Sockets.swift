import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

#if !canImport(Network)
    extension GatewayReachability {
        public static func probe(_ gateway: HostAddress, timeout: Duration = .seconds(5)) async -> GatewayReachability {
            await probe(host: gateway.host, port: gateway.port ?? defaultPort, timeout: timeout)
        }

        static func probe(host: String, port: UInt16, timeout: Duration) async -> GatewayReachability {
            await probeWithSockets(host: host, port: port, timeout: timeout)
        }
    }
#endif

extension GatewayReachability {
    /// The probe through POSIX sockets (Linux has no Network framework): as there, a failed attempt
    /// right after a network change (no route yet, the name not found) is tried again until the
    /// timeout decides. A cancelled probe ends at once.
    static func probeWithSockets(host: String, port: UInt16, timeout: Duration) async -> GatewayReachability {
        let deadline = ContinuousClock.now + timeout
        let probe = ResultLatch<GatewayReachability>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                probe.start(continuation)
                // The name lookup cannot be interrupted: the timer decides, the thread ends by itself.
                DispatchQueue.global(qos: .utility).async {
                    while !probe.isFinished, ContinuousClock.now < deadline {
                        if connectsToAny(
                            endpoints(host: host, port: port), until: deadline, stop: { probe.isFinished })
                        {
                            return probe.finish(.reachable)
                        }
                        Thread.sleep(forTimeInterval: min(0.5, max(0, (deadline - .now).timeInterval)))
                    }
                    probe.finish(.unreachable)
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout.timeInterval) {
                    probe.finish(.unreachable)
                }
            }
        } onCancel: {
            probe.finish(.unreachable)  // a superseded check ends at once
        }
    }

    /// An address to connect to (from `getaddrinfo`).
    struct Endpoint {
        let family: Int32
        let type: Int32
        let proto: Int32
        let address: [UInt8]
    }

    static func endpoints(host: String, port: UInt16) -> [Endpoint] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = streamSocket
        var found: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &found) == 0, let first = found else { return [] }
        defer { freeaddrinfo(first) }
        var endpoints: [Endpoint] = []
        var next: UnsafeMutablePointer<addrinfo>? = first
        while let current = next?.pointee {
            next = current.ai_next
            guard let address = current.ai_addr else { continue }
            let bytes = UnsafeRawBufferPointer(start: address, count: Int(current.ai_addrlen))
            endpoints.append(
                Endpoint(
                    family: current.ai_family, type: current.ai_socktype, proto: current.ai_protocol,
                    address: Array(bytes)))
        }
        return endpoints
    }

    /// Connects to all addresses at once (IPv6 and IPv4, several servers): one that never answers
    /// does not use up the time of the others. Reachable when any one connects (each closed at once,
    /// nothing is sent). Waits in short slices: `stop` (the probe already ended) ends it early.
    static func connectsToAny(
        _ endpoints: [Endpoint], until deadline: ContinuousClock.Instant, stop: () -> Bool = { false }
    ) -> Bool {
        var pending: [Int32] = []
        defer { pending.forEach { _ = close($0) } }
        for endpoint in endpoints {
            let descriptor = openSocket(endpoint)
            guard descriptor >= 0 else { continue }
            let started = endpoint.address.withUnsafeBytes { bytes in
                connect(
                    descriptor, bytes.baseAddress?.assumingMemoryBound(to: sockaddr.self),
                    socklen_t(endpoint.address.count))
            }
            if started == 0 {
                _ = close(descriptor)
                return true
            }
            if errno == EINPROGRESS { pending.append(descriptor) } else { _ = close(descriptor) }
        }
        while !pending.isEmpty, !stop() {
            let remaining = (deadline - .now).timeInterval
            guard remaining > 0 else { return false }
            var requests = pending.map { pollfd(fd: $0, events: Int16(POLLOUT), revents: 0) }
            let ready = poll(&requests, nfds_t(requests.count), Int32(min(remaining * 1000, 250).rounded(.up)))
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { return false }
            for request in requests where request.revents != 0 {
                var error: Int32 = 0
                var length = socklen_t(MemoryLayout<Int32>.size)
                if getsockopt(request.fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0, error == 0 { return true }
                _ = close(request.fd)
                pending.removeAll { $0 == request.fd }
            }
        }
        return false
    }

    /// A non-blocking socket that no process started meanwhile inherits.
    private static func openSocket(_ endpoint: Endpoint) -> Int32 {
        #if canImport(Glibc)
            return socket(
                endpoint.family, endpoint.type | Int32(SOCK_CLOEXEC.rawValue) | Int32(SOCK_NONBLOCK.rawValue),
                endpoint.proto)
        #else
            // macOS has no flags for it (and uses the Network framework; this is for the tests).
            let descriptor = socket(endpoint.family, endpoint.type, endpoint.proto)
            guard descriptor >= 0 else { return descriptor }
            _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
            _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
            return descriptor
        #endif
    }

    private static var streamSocket: Int32 {
        #if canImport(Glibc)
            Int32(SOCK_STREAM.rawValue)
        #else
            SOCK_STREAM
        #endif
    }
}
