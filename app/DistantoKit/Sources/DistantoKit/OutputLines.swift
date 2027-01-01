public import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// Splits the bytes a process writes into lines: at `\n`, `\r\n` or `\r`, the last line also
/// without one. (`FileHandle.bytes.lines`, which is on Apple platforms only, also ends lines at
/// U+0085, U+2028 and U+2029; the client writes none of them and nothing looks for them.)
public struct LineSplitter: Sendable {
    private var pending: [UInt8] = []
    /// The previous chunk ended with `\r`: a `\n` starting the next one belongs to it.
    private var afterCarriageReturn = false

    public init() {}

    public mutating func append(_ bytes: some Sequence<UInt8>) -> [String] {
        var lines: [String] = []
        for byte in bytes {
            defer { afterCarriageReturn = byte == 0x0D }
            switch byte {
            case 0x0A where afterCarriageReturn:
                continue
            case 0x0A, 0x0D:
                lines.append(Self.text(pending))
                pending.removeAll(keepingCapacity: true)
            default:
                pending.append(byte)
            }
        }
        return lines
    }

    /// The end of the output: what is left is the last line.
    public mutating func finish() -> String? {
        defer { pending.removeAll() }
        return pending.isEmpty ? nil : Self.text(pending)
    }

    /// Invalid UTF-8 becomes U+FFFD (like `FileHandle.bytes.lines`): a line is never lost.
    private static func text(_ bytes: [UInt8]) -> String {
        // swiftlint:disable:next optional_data_string_conversion
        String(decoding: bytes, as: UTF8.self)
    }
}

extension FileHandle {
    /// The lines written to this handle (the reading end of a pipe) as they arrive, until it closes
    /// or cannot be read (`onError` with the reason; `availableData` would raise an exception that
    /// Swift cannot catch).
    public func outputLines(onError: @escaping @Sendable (String) -> Void) -> AsyncStream<String> {
        let (lines, continuation) = AsyncStream<String>.makeStream()
        let splitter = LockedSplitter()
        readabilityHandler = { handle in
            var buffer = [UInt8](repeating: 0, count: 65536)
            var count = 0
            // Everything there is, also the end: when the process writes and exits at once, Linux
            // (libdispatch) reports both together, and this handler is not called again for the end.
            repeat {
                count = systemRead(handle.fileDescriptor, &buffer, buffer.count)
                if count < 0, errno == EINTR { continue }
                if count < 0, errno == EAGAIN { return }  // nothing yet after all
                guard count > 0 else { break }
                for line in splitter.append(buffer[0..<count]) { continuation.yield(line) }
                guard Self.hasMore(handle.fileDescriptor) else { return }
            } while true
            if count < 0 { onError(String(cString: strerror(errno))) }
            handle.readabilityHandler = nil
            if let last = splitter.finish() { continuation.yield(last) }
            continuation.finish()
        }
        continuation.onTermination = { [weak self] _ in self?.readabilityHandler = nil }
        return lines
    }

    /// Whether a read returns at once: with data, or because the other end is closed.
    private static func hasMore(_ descriptor: Int32) -> Bool {
        var state = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        return poll(&state, 1, 0) > 0
    }
}

/// The handler runs on a queue of the file handle, one call at a time; the lock keeps the compiler
/// sure of that.
private final class LockedSplitter: @unchecked Sendable {
    private let lock = NSLock()
    private var splitter = LineSplitter()

    func append(_ bytes: ArraySlice<UInt8>) -> [String] {
        lock.withLock { splitter.append(bytes) }
    }

    func finish() -> String? {
        lock.withLock { splitter.finish() }
    }
}
