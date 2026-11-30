public import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// The standard output of a helper process kept for its answer only: the PIN dialog's PIN (the RDP
/// client takes its first line as the PIN) and the card check's result. The card's PKCS#11 module
/// and the libraries the process loads may write to the standard output too; from the reservation
/// on, that goes to the standard error instead, never before or into the answer.
public enum ReservedOutput {
    /// Reserves the output; call it first thing, before any module or library is loaded.
    /// - Returns: where the answer goes (the original output); not inherited by the processes the
    ///   module may start (they would hold the pipe open).
    public static func reserve(
        output: Int32 = STDOUT_FILENO, errors: Int32 = STDERR_FILENO
    ) -> FileHandle {
        let saved = fcntl(output, F_DUPFD_CLOEXEC, 3)
        guard saved >= 0 else {
            // No output (closed): the answer goes nowhere, and no file opened later takes its place.
            let null = open("/dev/null", O_WRONLY)
            if null >= 0, null != output {
                _ = dup2(null, output)
                _ = close(null)
            }
            return FileHandle(fileDescriptor: output, closeOnDealloc: false)
        }
        if dup2(errors, output) < 0 {
            // No standard error (closed): what others write is lost rather than reaching the answer.
            let null = open("/dev/null", O_WRONLY | O_CLOEXEC)
            if null < 0 || dup2(null, output) < 0 { _ = close(output) }
            if null >= 0, null != output { _ = close(null) }
        }
        return FileHandle(fileDescriptor: saved, closeOnDealloc: false)
    }
}
