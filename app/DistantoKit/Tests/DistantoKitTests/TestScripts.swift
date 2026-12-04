import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Writes a shell script the tests run as a program: into a temporary file next to it, then moved
/// over it, so a script being run never reads a half-written one. The file is opened close-on-exec:
/// written through Foundation, its descriptor reached the programs other tests started meanwhile
/// (`sleep 30` kept it for 30 s), and Linux refuses to run a file still open for writing (ETXTBSY:
/// "cannot start the client" now and then when the tests ran in parallel). A program another test
/// starts at that very moment still holds it until it runs (microseconds, between fork and exec).
func writeScript(_ body: String, to url: URL) throws {
    func failure(_ code: POSIXErrorCode? = nil) -> POSIXError {
        POSIXError(code ?? POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    let path = url.path(percentEncoded: false)
    let temporary = path + ".\(UUID().uuidString).tmp"
    let descriptor = open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o755)
    guard descriptor >= 0 else { throw failure() }
    var closed = false
    defer {
        if !closed { close(descriptor) }
        unlink(temporary)  // only if it was not moved
    }
    let bytes = Array(("#!/bin/sh\n" + body).utf8)
    var written = 0
    while written < bytes.count {
        let count = bytes[written...].withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
        if count < 0, errno == EINTR { continue }
        guard count > 0 else { throw failure(count == 0 ? .EIO : nil) }
        written += count
    }
    // Executable whatever the umask was.
    guard fchmod(descriptor, 0o755) == 0 else { throw failure() }
    closed = true
    guard close(descriptor) == 0 else { throw failure() }
    guard rename(temporary, path) == 0 else { throw failure() }
}
