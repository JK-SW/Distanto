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
    /// Where no system store lists the card's certificates (Linux): the check reads them through the
    /// module (`PKCS11CardReading`) and this describes them; `readCertificates` is then not used.
    public var certificatesFromCheck: (@Sendable (PKCS11CardReading) -> [CardCertificate])?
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
    /// A check runs or is due (a card came or went, the check follows).
    public var isCheckPending: Bool { checkTask != nil || checkDue }
    /// The certificates (SHA-1) the module confirmed: a check found the card ready while they were
    /// listed. Kept while they are listed (waking up, checking again or another card do not undo it).
    public private(set) var confirmedSHA1s: Set<String> = []
    /// Reader holding the token (from the last check), redirected to the remote computer.
    public private(set) var tokenReader: String?
    /// What the module said about itself and the card in the last check (diagnostic information).
    public private(set) var moduleInfo: PKCS11ModuleInfo?
    /// The running check, until its result is used (or dropped as outdated).
    private var checkTask: Task<Void, Never>?
    /// PKCS#11 module to check with; set by the app.
    public var module: String? {
        didSet {
            guard oldValue != module, demoCard == nil else { return }
            cardsGeneration += 1
            forgetCheck()  // it was the other module's
            scheduleCheck()
        }
    }
    nonisolated public static let checkArgument = "--check-card"
    private var checkPending = false
    /// A card came or went (`CardEvent.reader`) and the check of the cards now starts when the
    /// change settles (`tokensChanged`): until then no check tells about them.
    private var checkDue = false
    /// How long `currentState` waits for that check to start (the change settles in about a second).
    static let checkDueWait: Duration = .seconds(3)
    /// Changes with the cards and the module: a check started before (`checkGeneration`) is outdated.
    private var cardsGeneration = 0
    private var checkGeneration = 0
    private let platform: CardPlatform
    private var demoCard: DemoCard? { platform.demoCard }
    /// The demo card is shown without any card software (`DemoCard.State.noMiddleware`).
    public var demoWithoutMiddleware: Bool { demoCard?.state == .noMiddleware }
    private var logger: AppLogger { platform.logger }

    /// A card was just inserted and its software is still reading it (`CardReadingState`).
    private(set) var reading = CardReadingState()
    public var isReadingCard: Bool { reading.isReading }
    /// A card is in some reader (`CardEvent.cardInSomeReader`), whether or not its software reads it.
    public private(set) var isCardInReader = false
    /// A card is in a reader, but the card software found nothing on it: no certificates, nothing being
    /// read or checked any more, and the module (when it checked: Linux) saw no token or one without
    /// certificates. Most likely the software does not know this card (a generic one, not the
    /// issuer's), or it is another card. A check that failed (timed out, the card busy) or a module
    /// that cannot be loaded says nothing about the card: not this.
    public var foundNothingOnCard: Bool {
        guard isCardInReader, certificates.isEmpty, !isReadingCard, !isCheckPending else { return false }
        switch pkcs11State {
        case nil, .noToken, .ready: return true
        case .failed, .moduleNotLoadable: return false
        }
    }
    private var readingGiveUp: Task<Void, Never>?
    /// Keeps the platform's watching going.
    private var watching: AnyObject?
    /// When a card was last taken out of a reader (`CardEvent.reader`).
    private var lastTakenOut: ContinuousClock.Instant?
    /// The certificates went while a card stayed in some reader and it is being read meanwhile
    /// (`show`); a card taken out of a reader ends it (they were that card's).
    private var readingAgain = false
    /// How close a card taken out and its certificates going are one change (either comes first).
    static let takenOutWindow: Duration = .seconds(3)

    public init(platform: CardPlatform) {
        self.platform = platform
        if let demoCard {
            certificates = demoCard.certificates(at: Date())
            pkcs11State = [.reinsert, .noCard, .unreadable].contains(demoCard.state) ? .noToken : .ready
            if demoCard.state == .reading { _ = reading.cardInReader(true, hasCertificates: false) }
            isCardInReader = ![.noCard, .noMiddleware].contains(demoCard.state)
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
            if !cardIn { cardTakenOut() }
            cardsChanged(cardTakenOut: !cardIn)
            onReaderChange?(reader, cardIn)
        }
    }

    /// With the certificates from the check (Linux): a card put in or taken out of a reader (or
    /// replaced: taken out and put in) makes a running check one of other cards. The certificates
    /// may be of a card taken out, so then they go now; those of a card still inserted stay when
    /// another one is put in. The check of the cards now (after the change of the cards, reported
    /// next) reads them all again.
    private func cardsChanged(cardTakenOut: Bool) {
        guard platform.certificatesFromCheck != nil else { return }
        cardsGeneration += 1
        forgetCheck()
        checkDue = true
        if cardTakenOut, !certificates.isEmpty { show([]) }
    }

    /// A card was taken out of a reader: certificates that went with it are not being read again.
    private func cardTakenOut() {
        lastTakenOut = .now
        guard readingAgain else { return }
        readingAgain = false
        readingGiveUp?.cancel()
        reading.gaveUp()
    }

    /// A reader reports a card seconds before its certificates are available: say so meanwhile.
    /// Whether a card answers in some reader only: a card taken out is reported by its reader
    /// (`CardEvent.reader`), a card that stops answering for a moment (after a reset) is no removal.
    private func cardInReader(_ present: Bool) {
        logger.info("Card in reader: \(public: present)")
        isCardInReader = present
        readingAgain = false
        let fromCheck = platform.certificatesFromCheck != nil
        readingGiveUp?.cancel()
        // A check of the cards now already told what is on them (the readers found at start, after
        // the first check): nothing is being read. Not when it found no card, but one is in a reader
        // now (put in right after it): that card is checked.
        let missed = fromCheck && present && checkTask == nil && pkcs11State == .noToken
        let known = fromCheck && checkTask == nil && pkcs11State != nil && !missed
        // A card came or went and the check of the cards now is due: being read until it ends.
        let read = !checkDue && (!certificates.isEmpty || known)
        if missed { refresh() }
        guard reading.cardInReader(present, hasCertificates: read) else { return }
        scheduleGivingUp()
    }

    /// Reading the card ends after a while even when no certificates come.
    private func scheduleGivingUp() {
        readingGiveUp?.cancel()
        let fromCheck = platform.certificatesFromCheck != nil
        // With the certificates from the check, its result ends the reading; this only in case
        // (without a module no check runs).
        let givesUpAfter =
            fromCheck && module != nil ? platform.checkTimeout + .seconds(5) : CardReadingState.givesUpAfter
        readingGiveUp = Task { [weak self] in
            try? await Task.sleep(for: givesUpAfter)
            guard !Task.isCancelled else { return }
            self?.reading.gaveUp()
        }
    }

    /// Re-reads the certificates of all inserted cards.
    /// - Returns: the cards changed (a check of them is started).
    @discardableResult
    public func refresh() -> Bool {
        guard demoCard == nil else { return false }
        guard platform.certificatesFromCheck == nil else {
            // The cards may have changed: only a new check tells (`certificatesFromCheck`), and the
            // last one may be of other cards.
            cardsGeneration += 1
            forgetCheck()
            scheduleCheck()
            return true
        }
        let found = platform.readCertificates()
        guard found != certificates else { return false }
        use(found: found)
        return true
    }

    /// Other certificates than before: the last check was of other cards.
    private func use(found: [CardCertificate]) {
        cardsGeneration += 1
        forgetCheck()
        show(found)
        // `onChange` may have set another module, which already started a check of these cards.
        if !(checkTask != nil && checkGeneration == cardsGeneration) { scheduleCheck() }
    }

    private func show(_ found: [CardCertificate]) {
        // Gone while the card stays in the reader (macOS reads the tokens again, e.g. after waking up):
        // being read until they come back or reading gives up, not a card found empty. Not when a card
        // was just taken out (another one stays in another reader): they were that card's.
        let justTakenOut = lastTakenOut.map { ContinuousClock.now - $0 < Self.takenOutWindow } ?? false
        if found.isEmpty, !certificates.isEmpty, isCardInReader, platform.certificatesFromCheck == nil,
            !justTakenOut, reading.cardInReader(true, hasCertificates: false)
        {
            readingAgain = true
            scheduleGivingUp()
        }
        if !found.isEmpty { readingAgain = false }
        certificates = found
        confirmedSHA1s.formIntersection(found.map(\.sha1))
        reading.certificatesChanged(found: !found.isEmpty)
        if !found.isEmpty { readingGiveUp?.cancel() }
        onChange?()
    }

    /// The last check is of other cards or another module.
    private func forgetCheck() {
        pkcs11State = nil
        tokenReader = nil
        moduleInfo = nil
    }

    /// Checks the card through the PKCS#11 module in a separate process (takes about 2–3 s).
    public func scheduleCheck() {
        guard demoCard == nil else { return }
        checkDue = false  // this one is of the cards now
        let fromCheck = platform.certificatesFromCheck
        // With the certificates from the check, it runs also without any known yet.
        guard let module, fromCheck != nil || !certificates.isEmpty else {
            forgetCheck()
            if fromCheck != nil, !certificates.isEmpty { use(found: []) }  // no module: no card to read
            return
        }
        guard checkTask == nil else {
            checkPending = true
            return
        }
        let executable = platform.checkExecutable
        let timeout = platform.checkTimeout
        checkGeneration = cardsGeneration
        let generation = cardsGeneration
        checkTask = Task { [weak self] in
            let reading = await Self.check(module: module, executable: executable, timeout: timeout)
            var found: [CardCertificate]?
            if let fromCheck { found = await Task.detached { fromCheck(reading) }.value }
            guard let self else { return }
            use(reading.result, found: found, generation: generation)
            self.checkTask = nil
            if self.checkPending {
                self.checkPending = false
                self.scheduleCheck()
            }
        }
    }

    /// The result of a check of the cards of `generation` (dropped if they changed meanwhile), with
    /// the certificates it read (`certificatesFromCheck`).
    private func use(_ result: PKCS11ProbeResult, found: [CardCertificate]?, generation: Int) {
        let reader = result.reader ?? "-"
        let state = result.state.encoded
        guard generation == cardsGeneration else {
            // The card was taken out or replaced, or the module changed, while it ran.
            logger.info("PKCS#11 check outdated, not used: \(public: state)")
            return
        }
        logger.info("PKCS#11 check: \(public: state), reader \(public: reader)")
        if let found {
            // This check is of these cards: no other one is started for them. One that failed (timed
            // out, crashed, the card busy) says nothing about them: the certificates stay. A module
            // that cannot be loaded reaches no card: those read through another one go.
            switch result.state {
            case .ready, .noToken, .moduleNotLoadable:
                logger.info("Certificates on the card: \(found.count)")
                if found != certificates { show(found) }
            case .failed:
                break
            }
            reading.gaveUp()  // read (or failed): "reading the card" ends
        }
        guard generation == cardsGeneration else { return }  // `onChange` set another module
        pkcs11State = result.state
        if result.state == .ready { confirmedSHA1s.formUnion(certificates.map(\.sha1)) }
        tokenReader = result.reader
        moduleInfo = result.info  // of this module and card only
    }

    /// The result of the last check; waits while a check is in progress or due after a card came or
    /// went. A check of cards that changed meanwhile does not count: the next one (if any cards are
    /// left) does.
    public func currentState() async -> PKCS11ProbeResult? {
        // The certificates of a card still inserted stay meanwhile, but not which reader holds the token.
        // A check running now may be outdated (dropped): the one due may still come after it.
        let deadline = ContinuousClock.now + Self.checkDueWait
        while !Task.isCancelled {
            if let task = checkTask {
                await task.value  // its result is used or dropped, and the next check started, if any
                if checkTask == task { break }  // the monitor is gone
            } else if checkDue, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            } else {
                break
            }
        }
        return pkcs11State.map { PKCS11ProbeResult(state: $0, reader: tokenReader, info: moduleInfo) }
    }

    nonisolated private static func check(
        module: String, executable: URL?, timeout: Duration
    ) async -> PKCS11CardReading {
        guard let executable else { return PKCS11CardReading(result: PKCS11ProbeResult(state: .moduleNotLoadable)) }
        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = [checkArgument, module]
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
                try process.run()
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(returning: PKCS11CardReading(result: PKCS11ProbeResult(state: .moduleNotLoadable)))
                return
            }
            // A hanging card driver must not block connecting (`checkTimeout`). The check runs in its
            // own process group (the app sets it when started with `checkArgument`), stopped as a
            // whole: a process the driver started goes too (`ProcessGroup.kill`).
            let group = process.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(Int(timeout / .milliseconds(1)))) {
                if process.isRunning { ProcessGroup.kill(leader: group) }
            }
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
