import Foundation
import Synchronization

/// Lets exactly one of several racing callbacks finish.
final class Once: Sendable {
    private let claimed = Mutex(false)

    func claim() -> Bool {
        claimed.withLock { claimed in
            defer { claimed = true }
            return !claimed
        }
    }
}

extension Duration {
    var timeInterval: TimeInterval {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

/// The result of `work` (run on a global queue), or `fallback` when it takes longer than `timeout`;
/// the work then goes on, its result unused (blocking system calls cannot be cancelled).
func withTimeout<T: Sendable>(_ timeout: Duration, fallback: T, _ work: @escaping @Sendable () -> T) async -> T {
    let once = Once()
    return await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            let result = work()
            if once.claim() { continuation.resume(returning: result) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout.timeInterval) {
            if once.claim() { continuation.resume(returning: fallback) }
        }
    }
}

/// The result of the asynchronous `work`, or `fallback` when it takes longer than `timeout`; the
/// work is then cancelled (also when the caller is), its result unused.
func withTimeout<T: Sendable>(
    _ timeout: Duration, fallback: T, cancelling work: @escaping @Sendable () async -> T
) async -> T {
    let task = Task { await work() }
    let once = Once()
    return await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
            Task {
                let result = await task.value
                if once.claim() { continuation.resume(returning: result) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout.timeInterval) {
                guard once.claim() else { return }
                task.cancel()
                continuation.resume(returning: fallback)
            }
        }
    } onCancel: {
        task.cancel()
    }
}

/// The first of several racing results (a thread, a timer, a callback, a cancellation) for a
/// continuation that may exist only later; the others are dropped.
final class ResultLatch<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?
    private var result: T?
    private var resumed = false

    var isFinished: Bool { lock.withLock { result != nil } }

    func start(_ continuation: CheckedContinuation<T, Never>) {
        lock.withLock { self.continuation = continuation }
        resumeIfFinished()
    }

    func finish(_ value: T) {
        lock.withLock { if result == nil { result = value } }
        resumeIfFinished()
    }

    private func resumeIfFinished() {
        let ready: (CheckedContinuation<T, Never>, T)? = lock.withLock {
            guard !resumed, let continuation, let result else { return nil }
            resumed = true
            return (continuation, result)
        }
        if let (continuation, result) = ready { continuation.resume(returning: result) }
    }
}
