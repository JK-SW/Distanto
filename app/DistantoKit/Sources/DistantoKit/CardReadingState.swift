import Synchronization

/// "Reading the card…": a reader reports an inserted card seconds before the card's software
/// offers its certificates. Shown from the insertion until certificates arrive, the card is
/// removed, or reading takes too long (the card has no sign-in certificates for us).
public struct CardReadingState: Equatable, Sendable {
    public static let givesUpAfter: Duration = .seconds(20)
    /// When the certificates can be read through the module instead (about 10 s with ProID+): the
    /// system hands them out within a few seconds, or not at all.
    static let givesUpWithModuleAfter: Duration = .seconds(10)

    /// How long to wait for the certificates. When they come from a check (`checkTimeout`), its result
    /// ends the reading; this only in case.
    static func givesUpAfter(checkTimeout: Duration?, moduleReads: Bool) -> Duration {
        if let checkTimeout { return checkTimeout + .seconds(5) }
        return moduleReads ? givesUpWithModuleAfter : givesUpAfter
    }

    public private(set) var isReading = false

    public init() {}

    /// A reader reported a card (`present`) or none. Returns whether reading started, so the caller
    /// schedules `gaveUp()` after `givesUpAfter`.
    public mutating func cardInReader(_ present: Bool, hasCertificates: Bool) -> Bool {
        isReading = present && !hasCertificates
        return isReading
    }

    /// The certificates on the inserted cards changed.
    public mutating func certificatesChanged(found: Bool) {
        if found { isReading = false }
    }

    public mutating func gaveUp() {
        isReading = false
    }
}

/// A question to the system that may block: asked outside of the actors, and never again while it is
/// not answered (each would block another thread).
final class BlockingQuestion: Sendable {
    static let timeout: Duration = .seconds(1)

    private let isOpen = Mutex(false)

    /// `nil`: no answer in time, or an earlier question is still open.
    func ask(timeout: Duration = timeout, _ question: @escaping @Sendable () -> Bool) async -> Bool? {
        let asks = isOpen.withLock { isOpen in
            defer { isOpen = true }
            return !isOpen
        }
        guard asks else { return nil }
        return await withTimeout(timeout, fallback: nil) { [self] in
            defer { isOpen.withLock { $0 = false } }
            return question()
        }
    }
}

/// Waiting for the certificates of a card from the system: `limit` at most, but only a moment
/// (`withheldLimit`) once it lists them without handing them out. It may start to list them only
/// seconds after the card was put in, so it is asked again and again (`BlockingQuestion`: a system that
/// does not answer does not prolong the wait).
struct CertificateWait {
    static let withheldLimit: Duration = .seconds(3)

    let limit: Duration
    var sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// Returns when the wait is over, or it was cancelled.
    @MainActor
    func run(isWithheld: @MainActor () async -> Bool) async {
        var waited: Duration = .zero
        var withheld = await isWithheld()
        while waited < limit {
            let pause = min(Self.withheldLimit, limit - waited)
            guard (try? await sleep(pause)) != nil else { return }
            waited += pause
            let still = await isWithheld()
            if withheld, still { return }
            withheld = still
        }
    }
}
