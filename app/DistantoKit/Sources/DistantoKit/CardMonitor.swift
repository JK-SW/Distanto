import Foundation
public import Observation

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
    /// Called when the module sees the card again that it did not see before.
    public var onRecovered: (() -> Void)?
    /// Whether the cards may be reset now: not while a connection uses them.
    public var mayReset: () -> Bool = { true }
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
    private(set) var checkTask: Task<Void, Never>?
    /// PKCS#11 module to check with; set by the app.
    public var module: String? {
        didSet {
            guard oldValue != module, demoCard == nil else { return }
            cardsGeneration += 1
            forgetCheck()  // it was the other module's
            if readsThroughModule {
                // What the other module read. The system is known to give nothing: no need to wait again.
                readsThroughModule = false
                show([])
                systemGaveNoCertificates()
            } else {
                scheduleCheck()
                expectCertificates()  // reading may have given up without a module
            }
        }
    }
    nonisolated public static let checkArgument = "--check-card"
    private var checkPending = false
    /// The system gave no certificates of the card in the reader: the check reads them through the
    /// module (`CardPlatform.certificatesFromModule`), until the system gives them or the card is gone.
    private var readsThroughModule = false
    /// The readers with a card in them, also a mute one (`CardEvent.reader`).
    private var readersWithCard: Set<String> = []
    var hasCard: Bool { isCardInReader || !readersWithCard.isEmpty }
    /// Reading through the module failed this many times in a row (another program may hold the card).
    private var failedReads = 0
    /// A card was put in beside one read through the module and is not read yet.
    private var hasUnreadCard = false
    /// Certificates of a card in a reader are awaited from the system (`scheduleGivingUp`).
    private(set) var isWaiting = false
    static let maximumFailedReads = 3
    /// The card was reset and the module still did not see it: not again and again (a reset may be
    /// reported as a change of the cards) until it was seen, the computer woke up or a connection ended.
    var resetTried = false
    /// A card came or went (`CardEvent.reader`) and the check of the cards now starts when the
    /// change settles (`tokensChanged`): until then no check tells about them.
    private var checkDue = false
    /// How long `currentState` waits for that check to start (the change settles in about a second).
    static let checkDueWait: Duration = .seconds(3)
    /// Changes with the cards and the module: a check started before (`checkGeneration`) is outdated.
    var cardsGeneration = 0
    private(set) var checkGeneration = 0
    let platform: CardPlatform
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
    /// read or checked any more, and the module (when it checked) saw no token or one without
    /// certificates (Linux; on macOS see `moduleSeesCard`). Most likely the software does not know this
    /// card (a generic one, not the issuer's), or it is another card. A check that failed (timed out, the
    /// card busy) or a module that cannot be loaded says nothing about the card: not this.
    public var foundNothingOnCard: Bool {
        guard isCardInReader, certificates.isEmpty, !isReadingCard, !isCheckPending else { return false }
        switch pkcs11State {
        case .ready: return !moduleSeesCard
        case nil, .noToken: return true
        case .failed, .moduleNotLoadable: return false
        }
    }
    /// The system gave no certificates, but its module knows the card (macOS): the card software is
    /// installed and works, the card only has no certificate.
    public var moduleSeesCard: Bool { readsThroughModule && pkcs11State == .ready }
    private var readingGiveUp: Task<Void, Never>?
    /// How long the system may take to hand out certificates it already lists.
    static let withheldGivesUpAfter: Duration = .seconds(3)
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
        // Whatever the order of the events: a card nobody reads or waits for is read in the end.
        defer { settle() }
        switch event {
        case .tokensChanged:
            refresh()
        case .wokeUp:
            resetTried = false
            failedReads = 0
            // The middleware may need a moment after waking up: check again, also the same cards.
            if !refresh() { scheduleCheck() }
        case .cardInSomeReader(let present):
            cardInReader(present)
        case .reader(let reader, let cardIn):
            if cardIn {
                readersWithCard.insert(reader)
                cardPutIn()
            } else {
                readersWithCard.remove(reader)
                cardTakenOut()
                forgetCardTakenOut()
            }
            cardsChanged(cardTakenOut: !cardIn)
            onReaderChange?(reader, cardIn)
        }
    }

    /// A connection ended. When its client did not find the card, or the last check did not find it
    /// ready – while the connection ran the card is not reset, and the check may have timed out waiting
    /// for the remote computer to finish with it – the card is checked now.
    public func connectionEnded(cardNotFound: Bool) {
        guard demoCard == nil, cardNotFound || ![nil, .ready].contains(pkcs11State) else { return }
        resetTried = false
        scheduleCheck()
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
        stopWaiting()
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
        stopWaiting()
        // A check of the cards now already told what is on them (the readers found at start, after
        // the first check): nothing is being read. Not when it found no card, but one is in a reader
        // now (put in right after it): that card is checked.
        let missed = fromCheck && present && checkTask == nil && pkcs11State == .noToken
        let known = fromCheck && checkTask == nil && pkcs11State != nil && !missed
        // A card came or went and the check of the cards now is due: being read until it ends.
        let read = !checkDue && (!certificates.isEmpty || known)
        if missed { refresh() }
        // A card that answers again after a check did not find it is checked again (while a connection
        // uses the card only once it ended: `connectionEnded`).
        if present, !fromCheck, mayReset(), !certificates.isEmpty || readsThroughModule, let pkcs11State,
            pkcs11State != .ready
        {
            scheduleCheck()
        }
        guard reading.cardInReader(present, hasCertificates: read) else { return }
        scheduleGivingUp()
    }

    /// Reading the card ends after a while even when no certificates come.
    private func scheduleGivingUp() {
        stopWaiting()
        isWaiting = true
        let fromCheck = platform.certificatesFromCheck != nil
        // With the certificates from the check, its result ends the reading; this only in case
        // (without a module no check runs).
        var givesUpAfter =
            fromCheck && module != nil ? platform.checkTimeout + .seconds(5) : CardReadingState.givesUpAfter
        if canReadThroughModule, platform.systemWithholdsCertificates() {
            givesUpAfter = Self.withheldGivesUpAfter
        }
        readingGiveUp = Task { [weak self] in
            try? await Task.sleep(for: givesUpAfter)
            guard !Task.isCancelled else { return }
            self?.systemGaveNoCertificates()
        }
    }

    private func stopWaiting() {
        readingGiveUp?.cancel()
        isWaiting = false
    }

    private var canReadThroughModule: Bool { platform.certificatesFromModule != nil && module != nil }

    /// Reading took too long: the module may still read the card ("reading" until that check ends).
    func systemGaveNoCertificates() {
        stopWaiting()
        hasUnreadCard = false
        guard canReadThroughModule, hasCard, certificates.isEmpty || readsThroughModule else {
            reading.gaveUp()
            return
        }
        logger.info("The system gives no certificates of the card: reading them through the module")
        readsThroughModule = true
        scheduleCheck()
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
        // Those read through the module stay while the system gives none and the card is not taken out.
        if found.isEmpty, readsThroughModule {
            // The card may answer again, or the module read it now.
            guard let pkcs11State, pkcs11State != .ready, checkTask == nil else { return false }
            scheduleCheck()
            return true
        }
        readsThroughModule = false
        hasUnreadCard = false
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
            !readsThroughModule, !justTakenOut, reading.cardInReader(true, hasCertificates: false)
        {
            readingAgain = true
            scheduleGivingUp()
        }
        if !found.isEmpty { readingAgain = false }
        certificates = found
        confirmedSHA1s.formIntersection(found.map(\.sha1))
        reading.certificatesChanged(found: !found.isEmpty)
        if !found.isEmpty { stopWaiting() }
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
        guard let module, fromCheck != nil || readsThroughModule || !certificates.isEmpty else {
            forgetCheck()
            if fromCheck != nil, !certificates.isEmpty { use(found: []) }  // no module: no card to read
            return
        }
        guard checkTask == nil else {
            checkPending = true
            return
        }
        let executable = platform.checkExecutable
        let describe = fromCheck ?? (readsThroughModule ? platform.certificatesFromModule : nil)
        // On Linux the check always reads the certificates; it needs no option for that.
        var request = CardCheckRequest(module: module, readsCertificates: fromCheck == nil && describe != nil)
        let timeout = request.readsCertificates ? PKCS11CardReading.readTimeout : platform.checkTimeout
        checkGeneration = cardsGeneration
        let generation = cardsGeneration
        checkTask = Task { [weak self] in
            var reading = await request.result(from: executable, timeout: timeout)
            let reset = request.mayNeedReset(reading.result.state) && self?.startReset(generation: generation) == true
            if reset {
                request.resetsMuteCards = true
                let again = await request.result(from: executable, timeout: timeout)
                // One that failed (timed out) says nothing: what the first one found stands.
                if case .failed = again.result.state {} else { reading = again }
            }
            var found: [CardCertificate]?
            if let describe {
                let reading = reading
                found = await Task.detached { describe(reading) }.value
            }
            guard let self else { return }
            use(reading.result, found: found, generation: generation, afterReset: reset)
            self.checkTask = nil
            if self.checkPending {
                self.checkPending = false
                self.scheduleCheck()
            }
        }
    }

    /// The module sees no card: whether to check once more, resetting a card that does not answer.
    private func startReset(generation: Int) -> Bool {
        guard platform.canResetCards, !resetTried, generation == cardsGeneration, mayReset() else { return false }
        resetTried = true
        logger.info("PKCS#11 check: no card, checking again after resetting a card that does not answer")
        return true
    }

    /// The result of a check of the cards of `generation` (dropped if they changed meanwhile), with
    /// the certificates it read (`certificatesFromCheck`).
    private func use(
        _ result: PKCS11ProbeResult, found: [CardCertificate]?, generation: Int, afterReset: Bool = false
    ) {
        let reader = result.reader ?? "-"
        let state = result.state.encoded
        guard generation == cardsGeneration else {
            // The card was taken out or replaced, or the module changed, while it ran.
            logger.info("PKCS#11 check outdated, not used: \(public: state)")
            return
        }
        logger.info("PKCS#11 check: \(public: state), reader \(public: reader)")
        if let found { use(found, of: result.state) }
        guard generation == cardsGeneration else { return }  // `onChange` set another module
        let wasReady = pkcs11State == nil || pkcs11State == .ready
        let recovered = result.state == .ready && (afterReset || !wasReady)
        pkcs11State = result.state
        if result.state == .ready { resetTried = false }
        if result.state == .ready { confirmedSHA1s.formUnion(certificates.map(\.sha1)) }
        tokenReader = result.reader
        moduleInfo = result.info  // of this module and card only
        if recovered { onRecovered?() }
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
}

/// Reading the certificates through the module.
extension CardMonitor {
    /// They may be of the card taken out: the system says which are left, or they are read again.
    func forgetCertificatesFromModule() {
        guard readsThroughModule else { return }
        readsThroughModule = false
        cardsGeneration += 1
        forgetCheck()
        hasUnreadCard = false
        if !certificates.isEmpty { show([]) }
    }

    /// The system gives the certificates of a card put in, or they are read through the module after a
    /// while: also of one put in beside a card read so (what a running check finds is then not all).
    private func cardPutIn() {
        guard canReadThroughModule else { return }
        failedReads = 0
        guard readsThroughModule else { return }
        cardsGeneration += 1
        hasUnreadCard = true
    }

    /// A card is in a reader, but its certificates are not known and nothing waits for them.
    func expectCertificates() {
        guard canReadThroughModule, hasCard, !isWaiting,
            hasUnreadCard || (certificates.isEmpty && !readsThroughModule)
        else { return }
        // A mute card is not being read, but the check after a while may reset it.
        if isCardInReader { _ = reading.cardInReader(true, hasCertificates: !certificates.isEmpty) }
        scheduleGivingUp()
    }

    /// Reading through the module failed (timed out, the driver crashed, another program holds the
    /// card) and no certificates are known: tried again a few times. Returns whether it will be.
    private func readAgain(after state: PKCS11CardState) -> Bool {
        guard case .failed = state else {
            failedReads = 0
            return false
        }
        guard readsThroughModule, certificates.isEmpty, hasCard else { return false }
        failedReads += 1
        guard failedReads < Self.maximumFailedReads else { return false }
        scheduleGivingUp()
        return true
    }

    /// The card is in the reader and known to the system or its software, but cannot be used now: it
    /// has to be inserted again. (A check that failed says nothing about certificates already known.)
    /// Not told while a check runs: the card may answer again (reset by the client, or by this check).
    public var needsReinsert: Bool {
        if !certificates.isEmpty { return pkcs11State == .noToken && !isCheckPending }
        guard hasCard, !isReadingCard, !isCheckPending, case .failed(let code) = pkcs11State else { return false }
        return readsThroughModule || code > 0  // Linux: the card's software reported an error
    }

    /// The certificates a check read (`certificatesFromCheck`, `certificatesFromModule`).
    private func use(_ found: [CardCertificate], of state: PKCS11CardState) {
        // This check is of these cards: no other one is started for them. One that failed (timed
        // out, crashed, the card busy) says nothing about them: the certificates stay. A module
        // that cannot be loaded reaches no card: those read through another one go.
        switch state {
        // Read through the module (macOS): a card not seen for a moment keeps them, as those the
        // system lists, and is told to be inserted again.
        case .noToken where readsThroughModule: break
        case .ready, .noToken, .moduleNotLoadable:
            logger.info("Certificates on the card: \(found.count)")
            if found != certificates { show(found) }
        case .failed:
            break
        }
        // Read (or failed): "reading the card" ends, unless it is tried again.
        if !readAgain(after: state) { reading.gaveUp() }
    }
}
