import Foundation

extension CardCheckRequest {
    /// Does it in a separate process: the middleware is loaded fresh and may hang or crash there.
    /// Cancelled, the process is stopped at once (as after `timeout`).
    func result(from executable: URL?, timeout: Duration) async -> PKCS11CardReading {
        guard let executable else { return PKCS11CardReading(result: PKCS11ProbeResult(state: .moduleNotLoadable)) }
        let running = RunningCheck()
        return await withTaskCancellationHandler {
            await result(from: executable, timeout: timeout, running: running)
        } onCancel: {
            running.stop()
        }
    }

    private func result(from executable: URL, timeout: Duration, running: RunningCheck) async -> PKCS11CardReading {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            // Read while it runs: the certificates may not fit in the pipe, and the check would wait.
            let output = OutputBuffer()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                // At the end of the output nothing more comes: stop asking (else it is asked again and again).
                if !output.read({ handle.availableData }) { handle.readabilityHandler = nil }
            }
            process.terminationHandler = { finished in
                // Not to the end of the output: a process the card driver started may hold the pipe.
                output.finish { pipe.fileHandleForReading.readAvailableWithoutWaiting() }
                pipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(
                    returning: PKCS11CardReading(
                        processOutput: String(bytes: output.data, encoding: .utf8) ?? "",
                        signal: finished.terminationReason == .uncaughtSignal ? finished.terminationStatus : nil))
            }
            do {
                guard try running.start(process) else {
                    pipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(returning: PKCS11CardReading(processOutput: "", signal: SIGKILL))
                    return
                }
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(returning: PKCS11CardReading(result: PKCS11ProbeResult(state: .moduleNotLoadable)))
                return
            }
            // A hanging card driver must not block connecting (`checkTimeout`). The check runs in its
            // own process group (the app sets it when started with `checkArgument`), stopped as a
            // whole: a process the driver started goes too (`ProcessGroup.kill`).
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(Int(timeout / .milliseconds(1)))) {
                running.stop()
            }
        }
    }
}

/// The check process, stopped from another thread: a check stopped before it started never starts.
private final class RunningCheck: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var stopped = false

    /// Returns false (nothing started) when the check was stopped already.
    func start(_ process: Process) throws -> Bool {
        try lock.withLock {
            guard !stopped else { return false }
            try process.run()
            self.process = process
            return true
        }
    }

    func stop() {
        lock.withLock {
            stopped = true
            guard let process, process.isRunning else { return }
            ProcessGroup.kill(leader: process.processIdentifier)
        }
    }
}

/// The output of the check process, collected while it runs (on the pipe's handler thread) and the
/// rest when it ended, one after the other in order; nothing is read after the end.
private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var collected = Data()
    private var finished = false

    var data: Data { lock.withLock { collected } }

    /// `available`: what the pipe has now (it is readable, so this does not wait). Returns false at
    /// the end of the output or after `finish`: nothing more to read here.
    func read(_ available: () -> Data) -> Bool {
        lock.withLock {
            guard !finished else { return false }
            let data = available()
            collected.append(data)
            return !data.isEmpty
        }
    }

    /// `rest`: stops the reading on the handler thread and reads what is left without waiting.
    func finish(_ rest: () -> Data) {
        lock.withLock {
            finished = true
            collected.append(rest())
        }
    }
}
