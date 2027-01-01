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

/// State of the whole app: profiles, the profile being edited and the sessions.
@MainActor
@Observable
public final class AppModel {
    /// The saved connections and the selected one.
    public private(set) var connections = ConnectionList()
    public var profiles: [ConnectionProfile] { connections.profiles }

    /// Profile shown in the editor sheet; `nil` when the sheet is closed.
    public var editing: ProfileEditor?
    public var isImportingRDP = false
    /// Delete was chosen in this connection's menu: the user is asked first (`confirmDeletion`).
    public var askingToDelete: ConnectionProfile?
    /// Error shown in an alert.
    public var alert: AppAlert?

    /// The connections started since the app runs, each with its running or last session.
    public internal(set) var sessions: [ConnectionSession] = []
    /// The connections waiting to sign in, in their order (`startNext`).
    @ObservationIgnored var queue: [UUID] = []
    /// The app is quitting (`stopAll`): nothing starts any more.
    @ObservationIgnored var isEnding = false
    /// The selected connection's session; one that never runs before it was started.
    public var session: SessionController { session(of: selectedProfile?.id)?.controller ?? idleSession }
    @ObservationIgnored private let idleSession: SessionController
    @ObservationIgnored let sessionPlatform: SessionPlatform
    @ObservationIgnored private let pinDialogs = PINDialogRelay()
    /// The desktops the clients were told about last (`updateDesktops`).
    @ObservationIgnored var shownDesktops: [DesktopSwitcher.Desktop] = []
    /// A client did not find the card while another connection still used it.
    @ObservationIgnored var cardNotFound = false
    public let cards: CardMonitor
    @ObservationIgnored let platform: AppPlatform
    let donation: DonationPrompt
    /// What automatic connection security remembered per connection.
    public let securityMemory: SecurityMemory
    /// Card certificates (SHA-1) whose root CA was not found on this network (`pkinitAnchor`).
    public var pkinitLookupFailed: Set<String> = []
    /// The one-time offer to support the author is shown (after a disconnect, see `DonationPrompt`).
    public private(set) var showsDonationOffer = false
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
    /// A connection's remote desktop was shown, and its session ended (with or without reaching it).
    public var onDesktopShown: ((UUID) -> Void)?
    public var onClientEnded: ((UUID, SessionEnd) -> Void)?
    /// The log button in a remote desktop's window was clicked; its connection is selected.
    public var onShowLog: (() -> Void)?
    /// Distanto's button in a remote desktop's window was clicked. On Linux with what lets the window
    /// come forward (`DesktopSwitcher.Request`), empty on macOS.
    public var onShowMainWindow: ((String) -> Void)?
    /// Show Desktop was clicked in Distanto's window: the connection whose remote desktop it is.
    @ObservationIgnored public var onOpenDesktop: ((UUID) -> Void)?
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
    let clientConfig: FreeRDPClientConfig?
    private let locator: PKCS11ModuleLocator
    @ObservationIgnored private var moduleChecker: ModuleTrustChecker
    var logger: AppLogger { platform.logger }
    /// The preferences the connections use (`AppPlatform.defaults`), e.g. for the diagnostics.
    public var defaults: UserDefaults { platform.defaults }

    public init(platform: AppPlatform) {
        self.platform = platform
        sessionPlatform = pinDialogs.platform(platform.session)
        idleSession = SessionController(platform: sessionPlatform)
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
        // Already at the start, not only with the next change or connection.
        for folder in [store?.fileURL.deletingLastPathComponent(), platform.session.logFiles.directory] {
            if let folder { AppDirectories.makePrivate(folder) }
        }
        load()
        refreshMiddleware()
        checkGateway(force: true)  // also when launched in the background (no activation)
        cards.onChange = { [weak self] in
            // A new card makes an old "no certificate" error irrelevant.
            self?.sessions.forEach { $0.controller.clearFinished() }
            // The card check that follows loads the module: check it first (cached while unchanged).
            self?.refreshMiddleware()
        }
        cards.mayReset = { [weak self] in self?.sessions.contains(where: \.controller.isRunning) != true }
        cards.onRecovered = { [weak self] in
            // The card works again: that the last connection did not find it is no longer true.
            for session in self?.sessions ?? []
            where session.controller.phase == .ended(.failed(.noCertificate)) {
                session.controller.clearFinished()
            }
        }
        cards.onReaderChange = { [weak self] reader, present in
            self?.sessions.forEach { $0.controller.cardInReader(reader, present: present) }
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
            self?.checkGateway(force: true, networkChanged: true)
        }
    }

    /// Checks in the background whether the selected connection's gateway port can be reached
    /// (`GatewayReachability`, scheduled by `GatewayCheckSchedule`), so a problem with the internet,
    /// the address or a firewall shows before Connect. Never while connected.
    /// - Parameter networkChanged: a failed attempt that said the gateway is unreachable is outdated
    ///   once the port answers. Not after another check: the port may answer while HTTPS fails, and the
    ///   user may just have been brought to the failure.
    public func checkGateway(force: Bool = false, networkChanged: Bool = false) {
        guard !platform.skipsGatewayCheck else { return }
        let gateway = selectedProfile?.gateway
        if gateway != gatewaySchedule.gateway {  // also while the connection runs: it is another one's
            gatewayCheck?.cancel()
            gatewayStatus = nil
        }
        guard !session.isRunning else { return }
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
            if networkChanged, result == .reachable, self.session.phase == .ended(.failed(.gatewayUnreachable)) {
                self.session.clearFinished()
            }
        }
    }

    /// A connection through this gateway was just made: a check from before is outdated.
    func gatewayAnswered(_ gateway: HostAddress) {
        guard gateway == selectedProfile?.gateway else { return }
        gatewayCheck?.cancel()
        gatewayStatus = .reachable
    }

    func offerDonation() { showsDonationOffer = true }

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
        guard let profile = selectedProfile else { return false }
        return !isBusy && profile.gateway != nil && sameComputer(as: profile) == nil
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

    /// The selected connection starts, waits or runs.
    public var isBusy: Bool { session(of: selectedProfile?.id)?.isActive == true }

    /// The buttons of a failed attempt that connect again work: not while the connection runs or
    /// another one uses its computer.
    public var canConnectAgain: Bool {
        guard let profile = selectedProfile else { return false }
        return !isBusy && sameComputer(as: profile) == nil
    }

    /// The certificate the selected connection signs in with.
    public var signInCertificate: CardCertificate? {
        cards.signInCertificate(preferredSHA1: selectedProfile?.certificateSHA1)
    }

    /// Connect was clicked for the selected connection and waits for the card check to finish.
    public var isPreparingConnection: Bool { session(of: selectedProfile?.id)?.isPreparing == true }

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
            // Only after reading every profile.
            securityMemory.keepOnly(profiles)
            clientConfig?.removeConnections(except: Set(profiles.map(\.id)))
            return
        }
        logger.error("Loading profiles: \(public: problem)")
        alert = AppAlert(problem)
    }

    /// The user picked another connection.
    public func select(_ id: UUID?) {
        guard connections.select(id) else { return }
        selectionChanged()
    }

    /// Each connection may name its own PKCS#11 module and gateway.
    private func selectionChanged() {
        persist()
        refreshMiddleware()
        checkGateway(force: true)
        cards.checkAgainDuringConnection()
    }

    /// The user came to the app's window.
    public func windowActivated() {
        checkGateway()
        cards.checkAgainDuringConnection()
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

    public func beginNewProfile() {
        editing = ProfileEditor(
            profile: nil, defaultName: platform.newConnectionName(), others: profiles,
            keepSessionActiveAvailable: keepSessionActiveAvailable)
    }

    /// Not a connection that starts or runs: it would go on with the settings from before.
    public func beginEditing(_ profile: ConnectionProfile) {
        guard !isActive(profile) else { return }
        editing = ProfileEditor(
            profile: profile, defaultName: profile.name, others: profiles,
            keepSessionActiveAvailable: keepSessionActiveAvailable)
    }

    public func save(_ profile: ConnectionProfile) {
        connections.save(profile)
        editing = nil
        // A new connection, or the module or gateway of this one may have changed.
        selectionChanged()
    }

    public func delete(_ profile: ConnectionProfile) {
        guard !isActive(profile) else { return }
        sessions.removeAll { $0.id == profile.id }
        queue.removeAll { $0 == profile.id }
        let selectionMoved = connections.delete(profile)
        securityMemory.forget(for: profile)
        if profiles.isEmpty { securityMemory.forgetAnchors() }
        if !profilesReadOnly { clientConfig?.removeConnections(except: Set(profiles.map(\.id))) }
        editing = nil
        if selectionMoved { selectionChanged() } else { persist() }
    }

    // MARK: - Middleware and connection

    public func refreshMiddleware() {
        if cards.demoWithoutMiddleware {  // a screenshot of the missing card software
            (moduleProblem, middleware, cards.module) = (nil, nil, nil)
            return
        }
        let (module, problem) = evaluateModule(of: selectedProfile)
        moduleProblem = problem
        middleware =
            locator.installed.first { $0.modulePath == module }
            ?? module.map { .init(name: URL(filePath: $0).lastPathComponent, modulePath: $0) }
        // A connection being prepared signs in through its own, whichever one is selected.
        if let prepared = sessions.lazy.compactMap(\.preparing).first {
            cards.module = evaluateModule(of: prepared).module
        } else {
            cards.module = middleware?.modulePath
        }
    }

    /// The card's module the connection uses, if it may be loaded: it is loaded into the client and
    /// sees the PIN (`ModuleTrust`).
    func evaluateModule(of profile: ConnectionProfile?) -> (module: String?, problem: ModuleProblem?) {
        let configured = profile?.pkcs11Module
        let approvals = moduleApprovals
        return ModuleProblem.evaluate(configured: configured, resolved: locator.resolve(configured: configured)) {
            moduleChecker.trust(ofModuleAt: $0, approvals: approvals)
        }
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
