import Dispatch

/// The certificates the system lists for the inserted cards (macOS). Asking for them blocks until the
/// card's software answers – tens of seconds after it crashed – so it is asked outside the main actor
/// and the app works with the last answer meanwhile.
@MainActor
public final class SystemCertificates {
    /// The last answer (empty before the first one), without those of the tokens removed since.
    public private(set) var certificates: [CardCertificate] = []
    /// Called after every answer, and when a removed token took its certificates along.
    public var onChange: (() -> Void)?

    private let read: @Sendable () -> [CardCertificate]
    private let queue = DispatchQueue(label: "io.github.jk-sw.distanto.certificates", qos: .userInitiated)
    private var isReading = false
    /// The cards changed while the system was being asked: its answer may be of those before.
    private var isOutdated = false
    /// The system answered at least once.
    public private(set) var hasAnswered = false
    /// Told of the next answer instead of `onChange` (`refresh(within:then:)`).
    private var awaiting: (@MainActor () -> Void)?
    private var awaitingLimit: Task<Void, Never>?

    /// - Parameter read: asks the system; may block.
    public init(read: @escaping @Sendable () -> [CardCertificate]) {
        self.read = read
    }

    /// The cards may have changed: asks again. While the system has not answered yet, only once it did
    /// (each question would block another thread).
    public func refresh() {
        guard !isReading else {
            isOutdated = true
            return
        }
        isReading = true
        queue.async { [weak self, read] in
            let found = read()
            Task { @MainActor in self?.answered(found) }
        }
    }

    /// Asks again and calls `handler` once the system answered, in place of `onChange`; with the last
    /// answer when it does not within `limit` (the answer is then reported by `onChange`).
    public func refresh(within limit: Duration, then handler: @escaping @MainActor () -> Void) {
        awaitingLimit?.cancel()
        awaiting = handler
        awaitingLimit = Task { [weak self] in
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            self?.takeAwaiting()?()
        }
        refresh()
    }

    private func takeAwaiting() -> (@MainActor () -> Void)? {
        defer { awaiting = nil }
        awaitingLimit?.cancel()
        return awaiting
    }

    /// A token was removed: its certificates go at once, whenever the system answers.
    public func tokenRemoved(_ tokenID: String) {
        let left = certificates.filter { $0.tokenID != tokenID }
        if left != certificates {
            certificates = left
            onChange?()
        }
        refresh()
    }

    private func answered(_ found: [CardCertificate]) {
        isReading = false
        if isOutdated {
            isOutdated = false
            refresh()
            return
        }
        hasAnswered = true
        certificates = found
        if let handler = takeAwaiting() { handler() } else { onChange?() }
    }
}
