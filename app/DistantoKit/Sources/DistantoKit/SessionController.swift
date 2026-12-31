public import Foundation
public import Observation

/// What a session needs from the platform it runs on.
/// Gets what a PIN dialog reports and the session ID it names.
public typealias PINDialogObserver = @MainActor @Sendable (PINDialogEvent, String?) -> Void

public struct SessionPlatform: Sendable {
    /// Keeps the computer awake (the display may turn off), saying why with
    /// `SessionOptions.preventSleepReason`; returns what lets it sleep again, or `nil` if it cannot.
    public var preventSleep: @MainActor @Sendable () -> (@MainActor @Sendable () -> Void)?
    /// Passes on what the PIN dialogs (their own processes) report: the event and the session ID
    /// they name (`PINDialogMessages`). Called once, when the session controller is made.
    public var observePINDialogs: @MainActor @Sendable (@escaping PINDialogObserver) -> Void
    /// Closes the PIN dialog of the session with this ID at once (`PINDialogMessages`).
    public var closePINDialog: @MainActor @Sendable (String) -> Void
    public var logger: AppLogger
    /// Where the logs of the last connections are kept.
    public var logFiles: SessionLogFiles

    public init(
        preventSleep: @escaping @MainActor @Sendable () -> (@MainActor @Sendable () -> Void)?,
        observePINDialogs: @escaping @MainActor @Sendable (@escaping PINDialogObserver) -> Void,
        closePINDialog: @escaping @MainActor @Sendable (String) -> Void, logger: AppLogger,
        logFiles: SessionLogFiles = .standard
    ) {
        self.preventSleep = preventSleep
        self.observePINDialogs = observePINDialogs
        self.closePINDialog = closePINDialog
        self.logger = logger
        self.logFiles = logFiles
    }
}

/// Runs the bundled FreeRDP client and follows its progress through the log it writes.
@MainActor
@Observable
public final class SessionController {
    /// `nil` before the first connection.
    public private(set) var phase: SessionPhase? {
        didSet { if phase != oldValue { onPhaseChange?() } }
    }
    /// Recent client log lines for the log window (never contains the PIN; the client never logs it).
    @ObservationIgnored public private(set) var log = LogBuffer(capacity: 5000) {
        didSet { if log.lines.isEmpty != !hasLog { hasLog = !log.lines.isEmpty } }
    }
    /// Observed instead of `log` where only its presence matters: it changes once per connection,
    /// not with every line.
    public private(set) var hasLog = false
    /// Observed by the detailed view of the log window, which shows `log`.
    public private(set) var logRevision = 0
    /// The important events of the connection, in words (the log window's default view). Only
    /// these entries are observed: most client lines change nothing in them.
    public private(set) var eventEntries: [ConnectionLog.Entry] = []
    @ObservationIgnored private var events = ConnectionLog()
    /// The log file of the shown connection; `nil` before the client started or if it could not be
    /// written. Copy Log and Save Log take the whole log from it.
    public private(set) var logFileURL: URL?

    private var process: Process?
    /// The last sessions' logs are also kept in files for support (never contain the PIN).
    private var logFile: FileHandle?
    private let platform: SessionPlatform
    private var logger: AppLogger { platform.logger }
    private var parser = SessionLogParser()

    /// The gateway is being checked before the client starts.
    private var preflight: Task<Void, Never>?
    /// Lines to the running client (`DesktopSwitcher`).
    @ObservationIgnored private var control: ClientControl?
    /// Lets the computer sleep again; set while the client runs (settings: prevent sleep).
    @ObservationIgnored private var awake: (@MainActor @Sendable () -> Void)? {
        didSet { oldValue?() }
    }
    /// How the PIN dialog of the current session ended, if it did not deliver a PIN.
    private var pinOutcome: PINDialogEvent?
    /// The PIN dialog says it is shown and has not sent a PIN, been cancelled or given up.
    private var pinDialogOpen = false
    /// The card went out of the redirected reader while the PIN dialog was open (`cardInReader`), and
    /// no PIN was sent nor the desktop shown since.
    private var cardTakenOutForPIN = false
    /// Names the current connection in the messages of its PIN dialog (`PINDialogMessages`).
    private var pinSession: String?
    /// The reader redirected to the computer in the current session (`FreeRDPCommand.smartCardReader`).
    private var redirectedReader: String?

    public var isRunning: Bool { process != nil || preflight != nil }
    /// The security the client negotiated with the computer in the current or last session.
    public var negotiatedSecurity: SecurityMethod? { parser.negotiatedSecurity }
    /// The computer whose certificate changed (`SessionFailure.computerCertificateChanged`).
    public var changedCertificateFingerprint: String? { parser.changedCertificateFingerprint }
    public var computerOffers: SecurityMethod? { parser.computerOffers }
    /// The client asked for the PIN in the current or last session (its dialog opened).
    public var pinRequested: Bool { parser.pinRequested }
    /// The gateway accepted the card's sign-in in the current or last session.
    public var gatewayAccepted: Bool { parser.gatewayAccepted }
    public var computerRequires: SecurityMethod? { parser.computerRequires }
    /// Cancel or Disconnect was chosen; the client is quitting (see `ClientStop`).
    public private(set) var isStopping = false
    /// Another remote desktop or program holds the card and the client waits for it.
    public private(set) var isCardInUse = false

    /// The process ID of the running client, to bring its window forward.
    public var clientProcessID: Int32? { process?.processIdentifier }

    /// Called when a connection reached the remote desktop and when a session ended.
    public var onConnected: (() -> Void)?
    public var onEnded: ((SessionEnd) -> Void)?
    /// The client asked to show the connection log (its title bar).
    public var onShowLog: (() -> Void)?
    /// Another remote desktop or Distanto was chosen in the client's window.
    var onShow: ((DesktopSwitcher.Request) -> Void)?
    var onPhaseChange: (() -> Void)?
    /// The remote computer works with the card now (called for every command).
    var onCardUsed: (() -> Void)?
    /// The log files of the other connections, which must stay.
    var logsInUse: () -> Set<URL> = { [] }

    public init(platform: SessionPlatform) {
        self.platform = platform
        platform.observePINDialogs { [weak self] event, client in self?.pinDialog(event, from: client) }
    }

    /// The PIN dialog runs in its own process and reports what happens to it (the platform passes
    /// its messages on). It names the connection it belongs to (`client`), so a dialog of another
    /// app instance or another process is ignored.
    func pinDialog(_ event: PINDialogEvent, from client: String?) {
        guard process != nil, let pinSession, PINDialogMessages.isFrom(session: pinSession, sender: client) else {
            return
        }
        if isStopping {
            // The client opened it after Cancel, before it ended: nobody should type a PIN now.
            if event == .shown { platform.closePINDialog(pinSession) }
            return
        }
        // Also when it asks again while reconnecting.
        pinDialogOpen = event == .shown
        if event == .submitted { cardTakenOutForPIN = false }  // the PIN went before the dialog closed
        switch (event, phase) {
        case (.shown, .starting?), (.shown, .authenticatingGateway?):
            parser.pinDialogShown()
            phase = .waitingForPIN
        case (.submitted, .waitingForPIN?):
            phase = .authenticatingGateway
        case (.cancelled, _), (.timedOut, _):
            pinOutcome = event
        default:
            break
        }
    }

    /// Checks the gateway with the system's certificate trust (keychain, revocation) and starts
    /// the client only if it is trusted, so a bad certificate never reaches the card.
    /// - Parameter preventSleep: keep the computer awake until the client ends.
    public func connect(_ command: FreeRDPCommand, gateway: HostAddress?, preventSleep: Bool = false) {
        guard !isRunning else { return }
        awake = preventSleep ? platform.preventSleep() : nil
        startLog(reconnects: command.reconnects)
        redirectedReader = command.smartCardReader
        changeEvents { $0.note(.connecting) }
        phase = .starting
        guard let gateway, let url = GatewayCheckResult.url(for: gateway) else {
            launch(command, gatewayTrusted: false)
            return
        }
        preflight = Task { [weak self] in
            let result = await GatewayCheckResult.probe(url)
            guard let self, !Task.isCancelled else { return }
            self.preflight = nil
            self.logger.info("Gateway check \(hashed: url): \(public: result)")
            if result == .untrusted || result == .unreachable {
                self.recordBeforeClient("gateway check before connecting: \(result)")
            }
            switch result {
            case .untrusted:
                self.end(.failed(.untrustedCertificate))
            case .unreachable:
                self.end(.failed(.gatewayUnreachable))
            case .trusted, .unknown:
                self.launch(command, gatewayTrusted: result == .trusted)
            }
        }
    }

    private func startLog(reconnects: Bool) {
        log.removeAll()
        logRevision += 1
        logFileURL = nil
        events = ConnectionLog(reconnects: reconnects)
    }

    /// The attempt ends before anything started.
    /// - Parameter reason: for the log.
    func fail(_ failure: SessionFailure, _ reason: String) {
        guard !isRunning else { return }
        startLog(reconnects: false)
        recordBeforeClient(reason)
        end(.failed(failure))
    }

    private func launch(_ command: FreeRDPCommand, gatewayTrusted: Bool) {
        do {
            try start(command, gatewayTrusted: gatewayTrusted)
        } catch {
            logger.error("Cannot start client: \(public: error.localizedDescription)")
            recordBeforeClient("cannot start the client: \(error.localizedDescription)")
            end(.failed(.other(error.localizedDescription)))
        }
    }

    /// Every way a connection attempt ends goes through here, so the app always learns about it.
    private func end(_ end: SessionEnd) {
        isStopping = false
        awake = nil
        changeEvents { $0.note(.ended(end)) }
        phase = .ended(end)
        onEnded?(end)
    }

    /// - Parameter gatewayTrusted: the system trusted the gateway's certificate (`GatewayCheckResult`).
    private func start(_ command: FreeRDPCommand, gatewayTrusted: Bool) throws {
        guard process == nil else { return }

        let process = Process()
        process.executableURL = command.executable
        process.arguments = command.arguments
        let pinSession = PINDialogMessages.newSessionID()
        var environment = command.processEnvironment(inheriting: ProcessInfo.processInfo.environment)
        environment[PINDialogMessages.sessionVariable] = pinSession
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let control = ClientControl()
        process.standardInput = control?.clientInput ?? FileHandle.nullDevice

        let (exits, exitContinuation) = AsyncStream<(status: Int32, crashed: Bool)>.makeStream()
        process.terminationHandler = { finished in
            exitContinuation.yield((finished.terminationStatus, finished.terminationReason == .uncaughtSignal))
            exitContinuation.finish()
        }

        forgetLastRun(command, gatewayTrusted: gatewayTrusted)
        // Addresses and names stay out of the system log (they end up in diagnostics reports); the
        // connection log file gets the full command line.
        logger.info("Starting client (\(command.arguments.count) arguments)")
        try process.run()
        control?.clientStarted()
        self.control = control
        // Only after it started: otherwise nothing would ever close the pipe and end the reading.
        let output = pipe.fileHandleForReading.outputLines { [logger] reason in
            logger.error("Reading client output failed: \(public: reason)")
        }
        self.process = process
        self.pinSession = pinSession
        // Only now: a client that cannot start would leave an empty log and push out an old one.
        let file = openLogFile()
        logFile = file?.handle
        logFileURL = file?.url
        try? logFile?.write(contentsOf: Data("Distanto: \(command.arguments.joined(separator: " "))\n".utf8))

        let reader = OutputReader()
        Task { [weak self] in
            for await line in output {
                // A process the client started (the PIN dialog) may keep the pipe open after
                // the client ended; what it writes then belongs to no session.
                guard self?.process === process else { break }
                self?.receive(line)
            }
            reader.done = true
        }
        // The session ends when the client exits, not when its output closes (see above); the last
        // lines (the reason it ended) get a moment to arrive.
        Task { [weak self] in
            for await exit in exits {
                var waited = 0
                while !reader.done, waited < 20 {
                    try? await Task.sleep(for: .milliseconds(50))
                    waited += 1
                }
                self?.finished(status: exit.status, crashed: exit.crashed)
            }
        }
    }

    private func forgetLastRun(_ command: FreeRDPCommand, gatewayTrusted: Bool) {
        parser = SessionLogParser(gatewayTrustedBySystem: gatewayTrusted, reconnects: command.reconnects)
        pinOutcome = nil
        pinDialogOpen = false
        cardTakenOutForPIN = false
        isCardInUse = false
    }

    /// Whether the client's output was read to its end.
    @MainActor
    private final class OutputReader {
        var done = false
    }

    /// Forgets the result of a finished connection (e.g. after the card was replaced).
    public func clearFinished() {
        if process == nil, case .ended = phase { phase = nil }
    }

    /// Cancels the connection attempt or disconnects: cancels the gateway check, or asks the client
    /// to quit and kills it if it does not (`ClientStop`). An open PIN dialog closes at once.
    public func stop() {
        if let preflight {
            preflight.cancel()
            self.preflight = nil
            end(.closedByUser)
        }
        guard let process, !isStopping else { return }
        isStopping = true
        parser.stopRequested()
        events.stopRequested()
        let pid = process.processIdentifier
        if let pinSession { platform.closePINDialog(pinSession) }
        Task { [weak self] in
            await ClientStop.run(
                connected: self?.phase?.hasDesktop == true,
                terminate: { process.terminate() },
                isRunning: { self?.process === process && process.isRunning },
                kill: {
                    self?.logger.error("Client did not quit, killing it")
                    _ = systemForceKill(pid)
                })
        }
    }

    /// A card was taken out of a reader or put in (`CardReaderWatcher`): listed while the client
    /// runs, if the reader is the one redirected to the computer.
    /// Taken out while the PIN dialog waits (also when reconnecting): nobody can sign in with it, so
    /// the dialog closes and the attempt ends saying so (`SessionFailure.cardTakenOut`) instead of
    /// waiting until the dialog gives up. Only with the reader redirected: with all of them, the card
    /// taken out may be another one.
    public func cardInReader(_ reader: String, present: Bool) {
        guard process != nil, ReaderSlots.isRedirected(reader, filter: redirectedReader) else { return }
        changeEvents { $0.cardInReader(present) }
        if !present, pinDialogOpen, !isStopping, let pinSession {
            logger.info("The card was taken out while the PIN dialog was open: closing it")
            pinDialogOpen = false  // once, however many readers or slots report it
            cardTakenOutForPIN = true
            platform.closePINDialog(pinSession)
        }
    }

    private func receive(_ line: String) {
        appendLog(line, kind: changeEvents { $0.consume(line) })
        // A full disk must not crash the app; the log window still has the line.
        try? logFile?.write(contentsOf: Data((line + "\n").utf8))
        if TitleBarControls.asksForLog(line) { onShowLog?() }
        if let request = DesktopSwitcher.request(in: line) { onShow?(request) }
        if line.contains(ConnectionLog.cardCommand) { onCardUsed?() }
        if let waits = ConnectionLog.cardWait(in: line) { isCardInUse = waits }
        let reconnectFailure = parser.reconnectFailure
        let next = parser.consume(line)
        if let failure = parser.reconnectFailure, failure != reconnectFailure {
            changeEvents { $0.reconnectFailed(failure, line: line) }
        }
        if let next {
            let restored = phase == .reconnecting
            let appears = next.desktopAppears(after: phase)
            phase = next
            if next == .connected { cardTakenOutForPIN = false }  // signed in after all
            if appears { onConnected?() }
            if next == .reconnecting {
                logger.info("Session reconnecting")
            } else if restored, next == .connected {
                logger.info("Session restored")
            }
        }
    }

    /// A failure before the client wrote anything: in the log window and in a log file of its own,
    /// so it can be copied and saved like any other.
    private func recordBeforeClient(_ text: String) {
        let line = "Distanto: \(text)"
        appendLog(line, kind: .error)
        guard let file = openLogFile() else { return }
        try? file.handle.write(contentsOf: Data((line + "\n").utf8))
        try? file.handle.close()
        logFileURL = file.url
    }

    private func appendLog(_ line: String, kind: LogLineKind) {
        log.append(line, kind: kind)
        logRevision += 1
    }

    /// Changes the events and publishes their entries only if they changed.
    private func changeEvents<Result>(_ change: (inout ConnectionLog) -> Result) -> Result {
        let revision = events.revision
        let result = change(&events)
        if events.revision != revision { eventEntries = events.entries }
        return result
    }

    private func finished(status: Int32, crashed: Bool) {
        process = nil
        control = nil
        pinSession = nil
        logger.info("Client exited with \(public: crashed ? "signal" : "status") \(status)")
        var result: SessionEnd
        if case .ended(let end) = parser.processExited(status: status, crashed: crashed) {
            result = end
        } else {
            // The parser always ends; never stay running.
            result = .failed(.other(SessionLogParser.exitDescription(status: status, crashed: crashed)))
        }
        switch (pinOutcome, result) {
        case (_, .failed) where cardTakenOutForPIN:
            result = .failed(.cardTakenOut)  // before Cancel: closing the dialog may report it
        case (.cancelled?, .failed):
            result = .closedByUser  // the user cancelled the PIN dialog
        case (.timedOut?, _):
            result = .failed(.pinTimedOut)
        default:
            break
        }
        if crashed || status != 0 {
            // The client cannot say it crashed; the detailed log and the file say how it ended. Red
            // only for a crash, not when Distanto (Disconnect) or someone else stopped it.
            let exit = SessionLogParser.exitDescription(status: status, crashed: crashed)
            let line = "Distanto: the client ended with \(exit)"
            let isCrash = crashed && !isStopping && SessionLogParser.isCrash(signal: status)
            appendLog(line, kind: isCrash ? .error : .normal)
            try? logFile?.write(contentsOf: Data((line + "\n").utf8))
        }
        try? logFile?.close()
        logFile = nil
        end(result)
    }
}

extension SessionController {
    private func openLogFile() -> (url: URL, handle: FileHandle)? {
        try? platform.logFiles.startNew(inUse: logsInUse())
    }

    /// Tells the client which remote desktops have a window, for the buttons in its own.
    func show(desktops: [DesktopSwitcher.Desktop], own: UUID) {
        control?.send(DesktopSwitcher.message(desktops, own: own))
    }

    /// The client's window comes forward (`DesktopSwitcher.activation`).
    func activate(token: String) {
        control?.send(DesktopSwitcher.activation(token: token))
    }
}
