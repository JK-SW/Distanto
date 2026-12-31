import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// The way from the app to a running client: a socket the client has as its standard input and
/// reads lines from (patch 0037, `DesktopSwitcher`). Nothing secret goes there, never the PIN.
///
/// A client that does not read or has ended must neither block nor end the app: a line that does
/// not fit is dropped (`MSG_DONTWAIT`), a closed socket raises no signal.
final class ClientControl {
    private let own: Int32
    /// The client's end; closed here once the client has it.
    private var client: Int32

    init?() {
        var ends: [Int32] = [-1, -1]
        #if canImport(Glibc)
            let type = Int32(SOCK_STREAM.rawValue)
        #else
            let type = SOCK_STREAM
        #endif
        guard socketpair(AF_UNIX, type, 0, &ends) == 0 else { return nil }
        (own, client) = (ends[0], ends[1])
        _ = fcntl(own, F_SETFD, FD_CLOEXEC)
        _ = fcntl(client, F_SETFD, FD_CLOEXEC)  // the client gets a copy as its standard input
        #if canImport(Darwin)
            var enabled: Int32 = 1
            _ = setsockopt(own, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        #endif
    }

    deinit {
        close(own)
        clientStarted()
    }

    /// For `Process.standardInput`.
    var clientInput: FileHandle { FileHandle(fileDescriptor: client, closeOnDealloc: false) }

    func clientStarted() {
        guard client >= 0 else { return }
        close(client)
        client = -1
    }

    /// Returns whether the client can read all of it (the few short lines always fit unless it hangs).
    @discardableResult
    func send(_ text: String) -> Bool {
        #if canImport(Darwin)
            let flags = MSG_DONTWAIT
        #else
            let flags = Int32(MSG_DONTWAIT) | Int32(MSG_NOSIGNAL)
        #endif
        let bytes = Array(text.utf8)
        return bytes.withUnsafeBytes { systemSend(own, $0.baseAddress, $0.count, flags) } == bytes.count
    }
}
