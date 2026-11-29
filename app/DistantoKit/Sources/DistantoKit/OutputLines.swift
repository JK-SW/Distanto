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
            var count = systemRead(handle.fileDescriptor, &buffer, buffer.count)
            while count < 0, errno == EINTR {
                count = systemRead(handle.fileDescriptor, &buffer, buffer.count)
            }
            if count < 0, errno == EAGAIN { return }  // nothing yet after all
            if count > 0 {
                for line in splitter.append(buffer[0..<count]) { continuation.yield(line) }
                return
            }
            if count < 0 { onError(String(cString: strerror(errno))) }
            handle.readabilityHandler = nil
            if let last = splitter.finish() { continuation.yield(last) }
            continuation.finish()
        }
        continuation.onTermination = { [weak self] _ in self?.readabilityHandler = nil }
        return lines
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
