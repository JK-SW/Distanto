public import Foundation
public import Observation

/// What the app's state needs from the platform it runs on.
@MainActor
public struct AppPlatform {
    public var session: SessionPlatform
    public var cards: CardPlatform
    /// Where the connections, what automatic security remembered and the client's settings are kept.
    public var profiles: ProfileStore?
    public var securityMemory: SecurityMemory
    public var clientConfig: FreeRDPClientConfig?
    /// The preferences (connection options, approved modules, hidden settings, the support offer).
    public var defaults: UserDefaults
    /// The domain `defaults` are saved in (`ModuleApprovals`).
    public var preferencesDomain: String
    /// Where the card's PKCS#11 modules are looked for, and how one is checked before it is loaded.
    public var moduleLocator: PKCS11ModuleLocator
    public var moduleChecker: ModuleTrustChecker
    /// The bundled RDP client and its Kerberos plugins (`FreeRDPCommand.client(in:)` on macOS).
    public var client: URL
    public var kerberosPlugins: URL
    /// How the client asks for the PIN with this PKCS#11 module (the app's own dialog).
    public var askPass: (String) -> AskPassCommand
    /// The display with the app's window, and all displays (the main one first).
    public var screen: () -> ScreenMetrics?
    public var displays: () -> [ConnectedDisplay]
    /// Texts in the user's language: the name of a new connection, the client's title bar and question.
    public var newConnectionName: () -> String
    public var titleBarControls: () -> TitleBarControls
    public var disconnectQuestion: () -> DisconnectQuestion
    /// Whether the gateway's port answers (`GatewayReachability.probe` on macOS).
    public var probeGateway: (HostAddress) async -> GatewayReachability
    /// The root CA above a card certificate (DER), for Kerberos (PKINIT); `nil` if not found.
    public var findRootCA: (Data) async -> Data?
    /// Opens a web page in the browser.
    public var open: (URL) -> Void
    /// Reports the network with a text that changes when it really changes (status, interfaces,
    /// routers); what it returns keeps the watching going.
    public var watchNetwork: (@escaping @MainActor (String) -> Void) -> AnyObject?
    /// Debug builds: no gateway check (example addresses in screenshots and UI tests never answer).
    public var skipsGatewayCheck: Bool
    /// Debug builds: added to the client's environment (e.g. a Kerberos trace).
    public var clientDebugEnvironment: [String: String]
    public var logger: AppLogger
    /// Linux: the running version and how the newest released one is downloaded (`NewVersionCheck`);
    /// `nil` never checks (macOS has Sparkle).
    public var newVersions: (current: String, download: () async -> String?)?

    public init(
        session: SessionPlatform, cards: CardPlatform, profiles: ProfileStore?, securityMemory: SecurityMemory,
        clientConfig: FreeRDPClientConfig?, defaults: UserDefaults, preferencesDomain: String,
        moduleLocator: PKCS11ModuleLocator = PKCS11ModuleLocator(),
        moduleChecker: ModuleTrustChecker = ModuleTrustChecker(),
        client: URL, kerberosPlugins: URL, askPass: @escaping (String) -> AskPassCommand,
        screen: @escaping () -> ScreenMetrics?, displays: @escaping () -> [ConnectedDisplay],
        newConnectionName: @escaping () -> String, titleBarControls: @escaping () -> TitleBarControls,
        disconnectQuestion: @escaping () -> DisconnectQuestion,
        probeGateway: @escaping (HostAddress) async -> GatewayReachability, findRootCA: @escaping (Data) async -> Data?,
        open: @escaping (URL) -> Void,
        watchNetwork: @escaping (@escaping @MainActor (String) -> Void) -> AnyObject?,
        skipsGatewayCheck: Bool = false, clientDebugEnvironment: [String: String] = [:], logger: AppLogger
    ) {
        self.session = session
        self.cards = cards
        self.profiles = profiles
        self.securityMemory = securityMemory
        self.clientConfig = clientConfig
        self.defaults = defaults
        self.preferencesDomain = preferencesDomain
        self.moduleLocator = moduleLocator
        self.moduleChecker = moduleChecker
        self.client = client
        self.kerberosPlugins = kerberosPlugins
        self.askPass = askPass
        self.screen = screen
        self.displays = displays
        self.newConnectionName = newConnectionName
        self.titleBarControls = titleBarControls
        self.disconnectQuestion = disconnectQuestion
        self.probeGateway = probeGateway
        self.findRootCA = findRootCA
        self.open = open
        self.watchNetwork = watchNetwork
        self.skipsGatewayCheck = skipsGatewayCheck
        self.clientDebugEnvironment = clientDebugEnvironment
        self.logger = logger
    }
}

/// State of the whole app: profiles, the profile being edited and the running session.
@MainActor
@Observable
public final class AppModel {
    /// The saved connections and the selected one.
    public private(set) var connections = ConnectionList()
    public var profiles: [ConnectionProfile] { connections.profiles }

    /// Profile shown in the editor sheet; `nil` when the sheet is closed.
    public var editing: ProfileEditor?
    public var isImportingRDP = false
    /// Error shown in an alert.
    public var alert: AppAlert?

    public let session: SessionController
    public let cards: CardMonitor
    @ObservationIgnored let platform: AppPlatform
    private let donation: DonationPrompt
    /// What automatic connection security remembered per connection.
    public let securityMemory: SecurityMemory
    /// The connection being made or last made and its security, for what follows its outcome.
    public private(set) var lastAttempt: (profile: ConnectionProfile, security: SecurityPlan)?
    /// Card certificates (SHA-1) whose root CA was not found on this network (`pkinitAnchor`).
    public var pkinitLookupFailed: Set<String> = []
    /// The one-time offer to support the author is shown (after a disconnect, see `DonationPrompt`).
    public private(set) var showsDonationOffer = false
    private var sessionReachedDesktop = false
    /// A newer released version to tell the user about (Linux, `NewVersionCheck`).
    public internal(set) var newVersion: String?
    let versionCheck: NewVersionCheck?
    var versionChecks: Task<Void, Never>?
    /// The download of the newest version (`AppPlatform.newVersions`), also for a check right after
    /// the setting is turned on.
    @ObservationIgnored var versionDownload: (() async -> String?)?
    /// The last check of the selected connection's gateway while idle (`nil`: none or not done).
    public private(set) var gatewayStatus: GatewayReachability?
    private var gatewayCheck: Task<Void, Never>?
    private var gatewaySchedule = GatewayCheckSchedule()
    /// Keeps the platform's watching of the network going (the platform's diagnostics may read it).
    @ObservationIgnored public private(set) var networkWatch: AnyObject?
    /// Status and interfaces of the network as last reported, to react only to real changes.
    private var networkSignature: String?
    private var networkSettling: Task<Void, Never>?
    /// The remote desktop was shown, and the session ended (with or without reaching it).
    public var onDesktopShown: (() -> Void)?
    public var onClientEnded: (() -> Void)?
    /// The log button in the remote desktop window's title bar was clicked.
    public var onShowLog: (() -> Void)?
    /// Opens the log window (a SwiftUI action, set by the main window's view).
    @ObservationIgnored public var openLogWindow: (() -> Void)?
    /// Opens the main window again after it was closed (as `openLogWindow`).
    @ObservationIgnored public var openMainWindow: (() -> Void)?
    /// The update settings and the last check (`Updater.diagnostics`), for the saved log.
    @ObservationIgnored public var updateStatus: (() -> [(String, String)])?
    public private(set) var middleware: PKCS11ModuleLocator.Middleware?

    private let store: ProfileStore?
    /// The connections must not be saved over (`ProfileStore.Loaded.canSave`).
    @ObservationIgnored private var profilesReadOnly = false
    private let clientConfig: FreeRDPClientConfig?
    private let locator: PKCS11ModuleLocator
    @ObservationIgnored private var moduleChecker: ModuleTrustChecker
    var logger: AppLogger { platform.logger }
    /// The preferences the connections use (`AppPlatform.defaults`), e.g. for the diagnostics.
    public var defaults: UserDefaults { platform.defaults }

    public init(platform: AppPlatform) {
        self.platform = platform
        session = SessionController(platform: platform.session)
        cards = CardMonitor(platform: platform.cards)
        donation = DonationPrompt(defaults: platform.defaults)
        versionCheck = platform.newVersions.map {
            NewVersionCheck(defaults: platform.defaults, currentVersion: $0.current)
        }
        locator = platform.moduleLocator
        moduleChecker = platform.moduleChecker
        store = platform.profiles
        securityMemory = platform.securityMemory
        clientConfig = platform.clientConfig
        load()
        refreshMiddleware()
        checkGateway(force: true)  // also when launched in the background (no activation)
        cards.onChange = { [weak self] in
            // A new card makes an old "no certificate" error irrelevant.
            self?.session.clearFinished()
            // The card check that follows loads the module: check it first (cached while unchanged).
            self?.refreshMiddleware()
        }
        cards.mayReset = { [weak self] in self?.session.isRunning != true }
        cards.onRecovered = { [weak self] in
            // The card works again: that the last connection did not find it is no longer true.
            guard let self, session.phase == .ended(.failed(.noCertificate)) else { return }
            session.clearFinished()
        }
        cards.onReaderChange = { [weak self] reader, present in
            self?.session.cardInReader(reader, present: present)
        }
        session.onConnected = { [weak self] in
            self?.sessionReachedDesktop = true
            self?.gatewayCheck?.cancel()  // a result from before the connection is outdated
            self?.gatewayStatus = .reachable  // the connection just proved it
            self?.donation.recordSuccessfulConnection()
            self?.rememberNegotiatedSecurity()
            self?.onDesktopShown?()
        }
        session.onShowLog = { [weak self] in self?.onShowLog?() }
        session.onEnded = { [weak self] end in
            guard let self else { return }
            defer { sessionReachedDesktop = false }
            onClientEnded?()
            securityOutcome(end)
            cards.connectionEnded(cardNotFound: end == .failed(.noCertificate))
            // Only after a normal disconnect from a working session, never after an error.
            if sessionReachedDesktop, end == .closedByUser, donation.isDue() { showsDonationOffer = true }
            // After an error the gateway may be the reason; a normal end needs no check. Not after
            // "gateway unreachable": the port may answer while HTTPS fails (e.g. a middlebox that
            // resets TLS), and the check would clear the error the user has just been shown.
            if end != .closedByUser, end != .failed(.gatewayUnreachable) { checkGateway(force: true) }
        }
        // Network changes (Wi-Fi off, cable plugged in, VPN, another Wi-Fi network – its router
        // differs) may change whether the gateway is reachable.
        networkWatch = platform.watchNetwork { [weak self] signature in self?.networkChanged(signature) }
        newVersion = versionCheck?.newVersion
        if let download = platform.newVersions?.download { checkForNewVersions(download: download) }
    }

    /// Re-checks the gateway when the network really changed (a network came or went, another
    /// interface), once it settles – a flapping Wi-Fi or VPN must not start a check on every report.
    /// The first report at launch only records the state: the start already checks.
    private func networkChanged(_ signature: String) {
        defer { networkSignature = signature }
        guard let previous = networkSignature, previous != signature else { return }
        pkinitLookupFailed = []  // the card's root CA may be downloadable now
        networkSettling?.cancel()
        networkSettling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.checkGateway(force: true)
        }
    }

    /// Checks in the background whether the selected connection's gateway port can be reached
    /// (`GatewayReachability`, scheduled by `GatewayCheckSchedule`), so a problem with the internet,
    /// the address or a firewall shows before Connect. Never while connected.
    public func checkGateway(force: Bool = false) {
        guard !platform.skipsGatewayCheck, !session.isRunning else { return }
        let gateway = selectedProfile?.gateway
        let decision = gatewaySchedule.decide(gateway: gateway, force: force)
        if decision.resetStatus {
            gatewayCheck?.cancel()
            gatewayStatus = nil
        }
        guard decision.check, let gateway else { return }
        gatewayCheck?.cancel()
        let probe = platform.probeGateway
        gatewayCheck = Task { [weak self] in
            let result = await probe(gateway)
            guard !Task.isCancelled, let self, self.selectedProfile?.gateway == gateway, !self.session.isRunning
            else { return }
            self.logger.info("Gateway port \(hashed: gateway): \(public: result)")
            self.gatewayStatus = result
            // A failed attempt that said the gateway is unreachable is outdated once it is back.
            if result == .reachable, self.session.phase == .ended(.failed(.gatewayUnreachable)) {
                self.session.clearFinished()
            }
        }
    }

    /// The support offer was used or closed; it is never shown again.
    public func finishDonationOffer(openingPage: Bool) {
        showsDonationOffer = false
        donation.finish()
        if openingPage { platform.open(ProjectLinks.donation) }
    }

    /// Everything needed to connect is in place.
    /// Connect is possible while the card check still runs; connecting then waits for its result.
    /// One rule with what the window shows: Connect works while the card is ready or being checked.
    public var isReadyToConnect: Bool {
        switch cardReadiness {
        case .ready, .checking: break  // Connect waits for the check
        default: return false
        }
        return !isBusy && selectedProfile?.gateway != nil
    }

    /// The gateway check to show: none during a session (it would be stale) or after this
    /// connection's attempt failed because the gateway did not answer (the failure says so).
    public var shownGatewayStatus: GatewayReachability? {
        GatewayReachability.shown(
            gatewayStatus, sessionRunning: session.isRunning, phase: lastAttemptIsSelected ? session.phase : nil)
    }

    /// The card is being read or checked (a spinner next to its state).
    public var isCardActive: Bool {
        cards.isReadingCard || cards.isChecking
    }

    public var cardReadiness: CardReadiness {
        CardReadiness.evaluate(
            moduleProblem: moduleProblem, hasMiddleware: middleware != nil,
            cards: InsertedCards(
                certificates: cards.certificates, isReading: cards.isReadingCard, needsReinsert: cardNeedsReinsert,
                // Not a check of a card the module confirmed already (after waking up): it stays ready.
                isChecking: cards.isCheckPending
                    && !(signInCertificate.map { cards.confirmedSHA1s.contains($0.sha1) } ?? false),
                isUnreadable: cardUnreadable, isKnown: cards.moduleSeesCard),
            signInCertificate: signInCertificate, at: Date())
    }

    /// A connection is starting (Connect waits for the card check) or running: the selected
    /// connection must not change (picker, Edit, New, Import).
    public var isBusy: Bool {
        session.isRunning || isPreparingConnection
    }

    /// The certificate the selected connection signs in with.
    public var signInCertificate: CardCertificate? {
        cards.signInCertificate(preferredSHA1: selectedProfile?.certificateSHA1)
    }

    /// Connect was clicked and waits for the card check to finish.
    public internal(set) var isPreparingConnection = false  // set by tests

    public private(set) var moduleProblem: ModuleProblem?

    public var selectedProfile: ConnectionProfile? { connections.selected }

    // MARK: - Profiles

    /// Reads the connections (see `ProfileStore.load` for damaged files) and says what went wrong.
    private func load() {
        guard let store else { return }
        let loaded = store.load()
        connections = ConnectionList(profiles: loaded.profiles, selectedID: loaded.selectedID)
        profilesReadOnly = !loaded.canSave
        guard let problem = loaded.problem else {
            securityMemory.keepOnly(profiles)  // only after reading every profile
            return
        }
        logger.error("Loading profiles: \(public: problem)")
        alert = AppAlert(problem)
    }

    /// The user picked another connection.
    public func select(_ id: UUID?) {
        // The running connection stays the selected one.
        guard !isBusy, connections.select(id) else { return }
        selectionChanged()
    }

    /// Each connection may name its own PKCS#11 module and gateway.
    private func selectionChanged() {
        persist()
        refreshMiddleware()
        checkGateway(force: true)
    }

    private func persist() {
        guard let store, !profilesReadOnly else { return }
        do {
            try store.save(profiles: connections.profiles, selectedID: connections.selectedID)
        } catch ProfileStore.StoreError.newerVersion {
            profilesReadOnly = true
            alert = .profilesFromNewerVersion
        } catch {
            logger.error("Cannot save profiles: \(public: error.localizedDescription)")
            alert = .profilesNotSaved
        }
    }

    /// The hidden setting offers keeping an idle session active in the editor.
    var keepSessionActiveAvailable: Bool { SessionOptions.keepSessionActiveAvailable(in: platform.defaults) }

    /// A new or edited connection would change the selected one while a connection starts or runs.
    public func beginNewProfile() {
        guard !isBusy else { return }
        editing = ProfileEditor(
            profile: nil, defaultName: platform.newConnectionName(),
            keepSessionActiveAvailable: keepSessionActiveAvailable)
    }

    public func beginEditing(_ profile: ConnectionProfile) {
        guard !isBusy else { return }
        editing = ProfileEditor(
            profile: profile, defaultName: profile.name, keepSessionActiveAvailable: keepSessionActiveAvailable)
    }

    public func save(_ profile: ConnectionProfile) {
        connections.save(profile)
        editing = nil
        // A new connection, or the module or gateway of this one may have changed.
        selectionChanged()
    }

    public func delete(_ profile: ConnectionProfile) {
        let selectionMoved = connections.delete(profile)
        securityMemory.forget(for: profile)
        if profiles.isEmpty { securityMemory.forgetAnchors() }
        editing = nil
        if selectionMoved { selectionChanged() } else { persist() }
    }

    // MARK: - Middleware and connection

    public func refreshMiddleware() {
        if cards.demoWithoutMiddleware {  // a screenshot of the missing card software
            (moduleProblem, middleware, cards.module) = (nil, nil, nil)
            return
        }
        let configured = selectedProfile?.pkcs11Module
        let approvals = moduleApprovals
        // The module is loaded into the client and sees the PIN (`ModuleTrust`).
        let (module, problem) = ModuleProblem.evaluate(
            configured: configured, resolved: locator.resolve(configured: configured)
        ) { moduleChecker.trust(ofModuleAt: $0, approvals: approvals) }
        moduleProblem = problem
        middleware =
            locator.installed.first { $0.modulePath == module }
            ?? module.map { .init(name: URL(filePath: $0).lastPathComponent, modulePath: $0) }
        cards.module = middleware?.modulePath
    }

    private var moduleApprovals: ModuleApprovals {
        get { ModuleApprovals(savedIn: platform.defaults, domain: platform.preferencesDomain) }
        set { newValue.save(in: platform.defaults) }
    }

    /// The user confirmed loading a module that is not from a verified publisher. The approval holds
    /// for this file only: if it changes, Distanto asks again.
    public func approveModule(path: String, sha256: String) {
        logger.info("Module approved by the user: \(hashed: path)")
        moduleApprovals.approve(path: path, sha256: sha256)
        refreshMiddleware()
    }

    /// - Parameter confirmingCertificate: the changed computer certificate the user trusts
    ///   (`trustNewComputerCertificate`), for this attempt only.
    public func connect(confirmingCertificate: String? = nil) {
        guard let profile = selectedProfile, !isPreparingConnection else { return }
        refreshMiddleware()
        guard profile.gateway != nil else {
            // Saved by an older version, which allowed connecting without a gateway.
            alert = .gatewayMissing  // Connect is disabled without a gateway; a safety net
            return
        }
        guard let module = middleware?.modulePath else {
            // A module problem (e.g. the module changed and needs approval) is shown in the window.
            if moduleProblem == nil { alert = .noMiddleware }
            return
        }
        let executable = platform.client
        guard let clientConfig, FileManager.default.isExecutableFile(atPath: executable.path(percentEncoded: false))
        else {
            alert = .clientMissing
            return
        }
        isPreparingConnection = true
        Task {
            defer { isPreparingConnection = false }
            // The card check (PKCS#11) may still run right after inserting the card or starting.
            let card = await cards.currentState()
            if card?.state == .noToken { return }
            guard let certificate = signInCertificate else { return }
            let (kerberos, plan) = await connectionSecurity(for: profile, certificate: certificate)
            guard let security = plan else {
                alert = .nlaUnavailable  // it could only fail, without saying why, or connect weaker
                return
            }
            do {
                try clientConfig.install(for: profile, kerberos: kerberos)
            } catch {
                logger.error("Cannot write the client settings: \(public: error)")
                alert = .clientSettingsNotSaved
                return
            }
            let options = SessionOptions(defaults: platform.defaults, question: platform.disconnectQuestion())
            do throws(FreeRDPCommand.BuildError) {
                var command = try FreeRDPCommand(
                    executable: executable, profile: profile, pkcs11Module: module,
                    config: clientConfig, askPass: platform.askPass(module), screen: platform.screen(),
                    certificateSHA1: certificate.sha1, smartCardReader: card?.reader, options: options,
                    security: security, confirmedCertificate: confirmingCertificate, displays: platform.displays(),
                    titleBar: platform.titleBarControls())
                command.environment.merge(platform.clientDebugEnvironment) { _, debug in debug }
                lastAttempt = (profile, security)
                session.connect(command, gateway: profile.gateway, preventSleep: options.preventSleep)
            } catch {
                logger.error("Cannot build the client command: \(public: error)")
                alert = AppAlert(error)
            }
        }
    }
}

extension AppModel {
    /// The signature of the module found when it was checked before loading (`ModuleTrustChecker`).
    public func checkedSignature(ofModuleAt path: String) -> ModuleSignature? {
        moduleChecker.checkedSignature(ofModuleAt: path)
    }

    /// The card is there but cannot be used until it is inserted again (`CardMonitor.needsReinsert`).
    public var cardNeedsReinsert: Bool { cards.needsReinsert }

    /// A card is in a reader, but the card software found nothing on it (`CardMonitor.foundNothingOnCard`).
    public var cardUnreadable: Bool { cards.foundNothingOnCard }
}
