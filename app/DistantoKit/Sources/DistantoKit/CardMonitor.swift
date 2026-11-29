public import Foundation
public import Observation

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
    /// The certificates with a private key on all inserted cards, read without the PIN.
    public var readCertificates: @MainActor @Sendable () -> [CardCertificate]
    /// Starts reporting the events; what it returns keeps the watching going (kept by the monitor).
    public var watch: @MainActor @Sendable (@escaping @MainActor @Sendable (CardEvent) -> Void) -> AnyObject?
    /// The app's executable, run with `CardMonitor.checkArgument` to check a card in its own process.
    public var checkExecutable: URL?
    public var logger: AppLogger
    /// Shows a ready card of this holder instead of the real ones (debug builds only: screenshots of
    /// the documentation, UI tests).
    public var demoCardHolder: String?

    public init(
        readCertificates: @escaping @MainActor @Sendable () -> [CardCertificate],
        watch: @escaping @MainActor @Sendable (@escaping @MainActor @Sendable (CardEvent) -> Void) -> AnyObject?,
        checkExecutable: URL?, logger: AppLogger, demoCardHolder: String? = nil
    ) {
        self.readCertificates = readCertificates
        self.watch = watch
        self.checkExecutable = checkExecutable
        self.logger = logger
        self.demoCardHolder = demoCardHolder
    }
}

/// Watches smart cards and tokens (the platform reports them) and lists their sign-in
/// certificates. Insertion and removal are reported by the system, so nothing is polled and the
/// card is never accessed with the PIN.
@MainActor
@Observable
public final class CardMonitor {
    /// Certificates with a private key on all inserted cards.
    public private(set) var certificates: [CardCertificate] = []

    /// The certificate to sign in with: the preferred one or the newest valid logon certificate.
    public func signInCertificate(preferredSHA1: String?) -> CardCertificate? {
        CardCertificate.signInCertificate(in: certificates, preferredSHA1: preferredSHA1, at: Date())
    }

    /// Called after the set of inserted cards changed.
    public var onChange: (() -> Void)?
    /// Called when a card was put in a reader (`true`) or taken out (`CardEvent.reader`).
    public var onReaderChange: ((String, Bool) -> Void)?

    /// What the PKCS#11 module (and therefore the RDP client) sees; `nil` until checked.
    public private(set) var pkcs11State: PKCS11CardState?
    public var isChecking: Bool { checkTask != nil }
    /// Reader holding the token (from the last check), redirected to the remote computer.
    public private(set) var tokenReader: String?
    /// What the module said about itself and the card in the last check (diagnostic information).
    public private(set) var moduleInfo: PKCS11ModuleInfo?
    /// The running check, until its result is used (or dropped as outdated).
    private var checkTask: Task<Void, Never>?
    /// PKCS#11 module to check with; set by the app.
    public var module: String? {
        didSet {
            guard oldValue != module else { return }
            cardsGeneration += 1
            forgetCheck()  // it was the other module's
            scheduleCheck()
        }
    }
    nonisolated public static let checkArgument = "--check-card"
    private var checkPending = false
    /// Changes with the cards and the module: a check started before (`checkGeneration`) is outdated.
    private var cardsGeneration = 0
    private var checkGeneration = 0
    private let platform: CardPlatform
    private var demoCardHolder: String? { platform.demoCardHolder }
    private var logger: AppLogger { platform.logger }

    /// A card was just inserted and its software is still reading it (`CardReadingState`).
    private(set) var reading = CardReadingState()
    public var isReadingCard: Bool { reading.isReading }
    private var readingGiveUp: Task<Void, Never>?
    /// Keeps the platform's watching going.
    private var watching: AnyObject?

    public init(platform: CardPlatform) {
        self.platform = platform
        if let demoCardHolder {
            certificates = [
                CardCertificate(
                    tokenID: "demo", holderName: demoCardHolder, sha1: String(repeating: "0", count: 40),
                    extendedKeyUsages: [CardCertificate.smartCardLogonOID],
                    notBefore: Date(), notAfter: Date().addingTimeInterval(365 * 24 * 3600))
            ]
            pkcs11State = .ready
            return
        }
        watching = platform.watch { [weak self] event in self?.handle(event) }
        refresh()
    }

    private func handle(_ event: CardEvent) {
        switch event {
        case .tokensChanged:
            refresh()
        case .wokeUp:
            // The middleware may need a moment after waking up: check again, also the same cards.
            if !refresh() { scheduleCheck() }
        case .cardInSomeReader(let present):
            cardInReader(present)
        case .reader(let reader, let cardIn):
            onReaderChange?(reader, cardIn)
        }
    }

    /// A reader reports a card seconds before its certificates are available: say so meanwhile.
    private func cardInReader(_ present: Bool) {
        logger.info("Card in reader: \(public: present)")
        readingGiveUp?.cancel()
        guard reading.cardInReader(present, hasCertificates: !certificates.isEmpty) else { return }
        readingGiveUp = Task { [weak self] in
            try? await Task.sleep(for: CardReadingState.givesUpAfter)
            guard !Task.isCancelled else { return }
            self?.reading.gaveUp()
        }
    }

    /// Re-reads the certificates of all inserted cards.
    /// - Returns: the cards changed (a check of them is started).
    @discardableResult
    public func refresh() -> Bool {
        guard demoCardHolder == nil else { return false }
        let found = platform.readCertificates()
        guard found != certificates else { return false }
        certificates = found
        cardsGeneration += 1
        reading.certificatesChanged(found: !found.isEmpty)
        if !found.isEmpty { readingGiveUp?.cancel() }
        forgetCheck()
        onChange?()
        // `onChange` may have set another module, which already started a check of these cards.
        if !(checkTask != nil && checkGeneration == cardsGeneration) { scheduleCheck() }
        return true
    }

    /// The last check is of other cards or another module.
    private func forgetCheck() {
        pkcs11State = nil
        tokenReader = nil
        moduleInfo = nil
    }

    /// Checks the card through the PKCS#11 module in a separate process (takes about 2–3 s).
    public func scheduleCheck() {
        guard demoCardHolder == nil else { return }
        guard let module, !certificates.isEmpty else {
            forgetCheck()
            return
        }
        guard checkTask == nil else {
            checkPending = true
            return
        }
        let executable = platform.checkExecutable
        checkGeneration = cardsGeneration
        let generation = cardsGeneration
        checkTask = Task { [weak self] in
            let result = await Self.check(module: module, executable: executable)
            guard let self else { return }
            let reader = result.reader ?? "-"
            let state = result.state.encoded
            if generation == self.cardsGeneration {
                self.logger.info("PKCS#11 check: \(public: state), reader \(public: reader)")
                self.pkcs11State = result.state
                self.tokenReader = result.reader
                self.moduleInfo = result.info  // of this module and card only
            } else {
                // The card was taken out or replaced, or the module changed, while it ran.
                self.logger.info("PKCS#11 check outdated, not used: \(public: state)")
            }
            self.checkTask = nil
            if self.checkPending {
                self.checkPending = false
                self.scheduleCheck()
            }
        }
    }

    /// The result of the last check; waits while a check is in progress. A check of cards that
    /// changed meanwhile does not count: the next one (if any cards are left) does.
    public func currentState() async -> PKCS11ProbeResult? {
        while let task = checkTask {
            await task.value  // its result is used or dropped, and the next check started, if any
            if checkTask == task { break }  // the monitor is gone
        }
        return pkcs11State.map { PKCS11ProbeResult(state: $0, reader: tokenReader, info: moduleInfo) }
    }

    nonisolated private static func check(module: String, executable: URL?) async -> PKCS11ProbeResult {
        guard let executable else { return PKCS11ProbeResult(state: .moduleNotLoadable) }
        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = [checkArgument, module]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in
                // Not to the end of the output: a process the card driver started may hold the pipe.
                let output = pipe.fileHandleForReading.readAvailableWithoutWaiting()
                continuation.resume(
                    returning: PKCS11ProbeResult(
                        processOutput: String(bytes: output, encoding: .utf8) ?? "",
                        signal: finished.terminationReason == .uncaughtSignal ? finished.terminationStatus : nil))
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: PKCS11ProbeResult(state: .moduleNotLoadable))
                return
            }
            // A hanging card driver must not block connecting (`checkTimeout`). The check runs in its
            // own process group (the app sets it when started with `checkArgument`), stopped as a
            // whole: a process the driver started goes too (`ProcessGroup.kill`).
            let group = process.processIdentifier
            let timeout = PKCS11ProbeResult.checkTimeout.components.seconds
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(Int(timeout))) {
                if process.isRunning { ProcessGroup.kill(leader: group) }
            }
        }
    }
}
