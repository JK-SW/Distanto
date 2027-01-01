public import Foundation

/// What the platform reports about the cards (`CardPlatform.watch`).
public enum CardEvent: Sendable {
    /// A card (token) was inserted or removed: the certificates may have changed.
    case tokensChanged
    /// The computer woke up: the middleware may need a moment, the cards are read again.
    case wokeUp
    /// A card is in some reader (`true`: being read or readable) or in none (`ReaderSlots`).
    case cardInSomeReader(Bool)
    /// A card was put in this reader (`true`) or taken out, or the reader was unplugged with it.
    case reader(String, cardIn: Bool)
}

/// What the card monitor needs from the platform.
public struct CardPlatform: Sendable {
    /// The certificates with a private key on all inserted cards, read without the PIN. Must not block:
    /// the last ones known; newer ones are reported as `CardEvent.tokensChanged`.
    public var readCertificates: @MainActor @Sendable () -> [CardCertificate]
    /// The certificates are not known yet, the system has not answered since the start: a card is being
    /// read, not missing.
    public var awaitsCertificates: @MainActor @Sendable () -> Bool = { false }
    /// Starts reporting the events; what it returns keeps the watching going (kept by the monitor).
    public var watch: @MainActor @Sendable (@escaping @MainActor @Sendable (CardEvent) -> Void) -> AnyObject?
    /// The app's executable, run with `CardMonitor.checkArgument` to check a card in its own process.
    public var checkExecutable: URL?
    /// Where no system store lists the card's certificates (Linux): the check reads them through the
    /// module (`PKCS11CardReading`) and this describes them; `readCertificates` is then not used.
    public var certificatesFromCheck: (@Sendable (PKCS11CardReading) -> [CardCertificate])?
    /// Where a system store lists the certificates (macOS) but may fail to: describes those the check
    /// read through the module instead, once the system gave none for a card in a reader.
    public var certificatesFromModule: (@Sendable (PKCS11CardReading) -> [CardCertificate])?
    /// The system lists a card's certificates but does not hand them out (`readCertificates` gives
    /// none): no point in waiting for them long. Not called on the main actor: it may block until the
    /// card's software is done with the card (`BlockingQuestion`).
    public var systemWithholdsCertificates: @Sendable () -> Bool = { false }
    /// A card the module does not see may be mute after the computer slept: the check can reset it
    /// (`CardCheckRequest.resetsMuteCards`).
    public var canResetCards = false
    /// How long a check may take before it is stopped (reading the certificates takes longer).
    public var checkTimeout: Duration
    public var logger: AppLogger
    /// Shows a made-up card instead of the real ones (debug builds only: screenshots of the
    /// documentation, UI tests).
    public var demoCard: DemoCard?

    public init(
        readCertificates: @escaping @MainActor @Sendable () -> [CardCertificate],
        watch: @escaping @MainActor @Sendable (@escaping @MainActor @Sendable (CardEvent) -> Void) -> AnyObject?,
        checkExecutable: URL?, logger: AppLogger, demoCard: DemoCard? = nil,
        certificatesFromCheck: (@Sendable (PKCS11CardReading) -> [CardCertificate])? = nil,
        checkTimeout: Duration = PKCS11ProbeResult.checkTimeout
    ) {
        self.readCertificates = readCertificates
        self.watch = watch
        self.checkExecutable = checkExecutable
        self.certificatesFromCheck = certificatesFromCheck
        self.checkTimeout = checkTimeout
        self.logger = logger
        self.demoCard = demoCard
    }
}
