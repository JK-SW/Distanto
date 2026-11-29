import AppKit
import DistantoKit
import Foundation
import Network
import OSLog
import Observation
import Security

/// State of the whole app: profiles, the profile being edited and the running session.
@MainActor
@Observable
final class AppModel {
    /// The saved connections and the selected one.
    private(set) var connections = ConnectionList()
    var profiles: [ConnectionProfile] { connections.profiles }

    /// Profile shown in the editor sheet; `nil` when the sheet is closed.
    var editing: ProfileEditor?
    var isImportingRDP = false
    /// Error shown in an alert.
    var alert: AppAlert?

    let session = SessionController()
    let cards = CardMonitor()
    private let donation = DonationPrompt()
    /// What automatic connection security remembered per connection.
    let securityMemory = SecurityMemory.standard()
    /// The connection being made or last made and its security, for what follows its outcome.
    private(set) var lastAttempt: (profile: ConnectionProfile, security: SecurityPlan)?
    /// Card certificates (SHA-1) whose root CA was not found on this network (`pkinitAnchor`).
    var pkinitLookupFailed: Set<String> = []
    /// The one-time offer to support the author is shown (after a disconnect, see `DonationPrompt`).
    private(set) var showsDonationOffer = false
    private var sessionReachedDesktop = false
    /// The last check of the selected connection's gateway while idle (`nil`: none or not done).
    private(set) var gatewayStatus: GatewayReachability?
    private var gatewayCheck: Task<Void, Never>?
    private var gatewaySchedule = GatewayCheckSchedule()
    let networkMonitor = NWPathMonitor()
    /// Status and interfaces of the network as last reported, to react only to real changes.
    private var networkSignature: String?
    private var networkSettling: Task<Void, Never>?
    /// The remote desktop was shown, and the session ended (with or without reaching it).
    var onDesktopShown: (() -> Void)?
    var onClientEnded: (() -> Void)?
    /// The log button in the remote desktop window's title bar was clicked.
    var onShowLog: (() -> Void)?
    /// Opens the log window (a SwiftUI action, set by the main window's view).
    @ObservationIgnored var openLogWindow: (() -> Void)?
    /// The update settings and the last check (`Updater.diagnostics`), for the saved log.
    @ObservationIgnored var updateStatus: (() -> [(String, String)])?
    private(set) var middleware: PKCS11ModuleLocator.Middleware?

    private let store: ProfileStore?
    /// The connections must not be saved over (`ProfileStore.Loaded.canSave`).
    @ObservationIgnored private var profilesReadOnly = false
    private let clientConfig: FreeRDPClientConfig?
    private let locator = PKCS11ModuleLocator()
    @ObservationIgnored private var moduleChecker = ModuleTrustChecker()
    let logger = Logger(subsystem: "io.github.jk-sw.distanto", category: "app")

    init() {
        store = try? ProfileStore.standard()
        clientConfig = try? FreeRDPClientConfig.standard()
        load()
        refreshMiddleware()
        checkGateway(force: true)  // also when launched in the background (no activation)
        cards.onChange = { [weak self] in
            // A new card makes an old "no certificate" error irrelevant.
            self?.session.clearFinished()
            // The card check that follows loads the module: check it first (cached while unchanged).
            self?.refreshMiddleware()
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
            // Only after a normal disconnect from a working session, never after an error.
            if sessionReachedDesktop, end == .closedByUser, donation.isDue() { showsDonationOffer = true }
            // After an error the gateway may be the reason; a normal end needs no check. Not after
            // "gateway unreachable": the port may answer while HTTPS fails (e.g. a middlebox that
            // resets TLS), and the check would clear the error the user has just been shown.
            if end != .closedByUser, end != .failed(.gatewayUnreachable) { checkGateway(force: true) }
        }
        // Network changes (Wi-Fi off, cable plugged in, VPN, another Wi-Fi network – its router
        // differs) may change whether the gateway is reachable.
        networkMonitor.pathUpdateHandler = { [weak self] path in
            let interfaces = path.availableInterfaces.map(\.name).sorted().joined(separator: ",")
            let routers = path.gateways.map { "\($0)" }.sorted().joined(separator: ",")
            let signature = "\(path.status) \(interfaces) \(routers)"
            Task { @MainActor in self?.networkChanged(signature) }
        }
        networkMonitor.start(queue: .main)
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
    func checkGateway(force: Bool = false) {
        #if DEBUG
            // Screenshots and UI tests use example addresses that never answer.
            let environment = ProcessInfo.processInfo.environment
            if environment["DISTANTO_DEMO_CARD"] != nil || environment["DISTANTO_NO_GATEWAY_CHECK"] != nil { return }
        #endif
        guard !session.isRunning else { return }
        let gateway = selectedProfile?.gateway
        let decision = gatewaySchedule.decide(gateway: gateway, force: force)
        if decision.resetStatus {
            gatewayCheck?.cancel()
            gatewayStatus = nil
        }
        guard decision.check, let gateway else { return }
        gatewayCheck?.cancel()
        gatewayCheck = Task { [weak self] in
            let result = await GatewayReachability.probe(gateway)
            guard !Task.isCancelled, let self, self.selectedProfile?.gateway == gateway, !self.session.isRunning
            else { return }
            let text = String(describing: result)
            self.logger.info("Gateway port \(gateway, privacy: .private(mask: .hash)): \(text, privacy: .public)")
            self.gatewayStatus = result
            // A failed attempt that said the gateway is unreachable is outdated once it is back.
            if result == .reachable, self.session.phase == .ended(.failed(.gatewayUnreachable)) {
                self.session.clearFinished()
            }
        }
    }

    /// The support offer was used or closed; it is never shown again.
    func finishDonationOffer(openingPage: Bool) {
        showsDonationOffer = false
        donation.finish()
        if openingPage { NSWorkspace.shared.open(ProjectLinks.donation) }
    }

    /// Everything needed to connect is in place.
    /// Connect is possible while the card check still runs; connecting then waits for its result.
    /// One rule with what the window shows: Connect works exactly while the card reads as ready.
    var isReadyToConnect: Bool {
        guard case .ready = cardReadiness else { return false }
        return !isBusy && selectedProfile?.gateway != nil
    }

    /// The gateway check to show: none during a session (it would be stale) or after an attempt
    /// that failed because the gateway did not answer (the failure says so).
    var shownGatewayStatus: GatewayReachability? {
        guard !session.isRunning, session.phase != .ended(.failed(.gatewayUnreachable)) else { return nil }
        return gatewayStatus
    }

    /// The card is being read or checked (a spinner next to its state).
    var isCardActive: Bool {
        cards.isReadingCard || cards.isChecking
    }

    var cardReadiness: CardReadiness {
        CardReadiness.evaluate(
            moduleProblem: moduleProblem, hasMiddleware: middleware != nil,
            cards: InsertedCards(
                certificates: cards.certificates, isReading: cards.isReadingCard, needsReinsert: cardNeedsReinsert),
            signInCertificate: signInCertificate, at: Date())
    }

    /// A connection is starting (Connect waits for the card check) or running: the selected
    /// connection must not change (picker, Edit, New, Import).
    var isBusy: Bool {
        session.isRunning || isPreparingConnection
    }

    /// The certificate the selected connection signs in with.
    var signInCertificate: CardCertificate? {
        cards.signInCertificate(preferredSHA1: selectedProfile?.certificateSHA1)
    }

    /// Connect was clicked and waits for the card check to finish.
    private(set) var isPreparingConnection = false

    private(set) var moduleProblem: ModuleProblem?

    var selectedProfile: ConnectionProfile? { connections.selected }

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
        logger.error("Loading profiles: \(String(describing: problem), privacy: .public)")
        alert = AppAlert(problem)
    }

    /// The user picked another connection.
    func select(_ id: UUID?) {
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
            logger.error("Cannot save profiles: \(error.localizedDescription, privacy: .public)")
            alert = .profilesNotSaved
        }
    }

    /// The hidden setting offers keeping an idle session active in the editor.
    private static var keepSessionActiveAvailable: Bool { SessionOptions.keepSessionActiveAvailable(in: .standard) }

    /// A new or edited connection would change the selected one while a connection starts or runs.
    func beginNewProfile() {
        guard !isBusy else { return }
        editing = ProfileEditor(
            profile: nil, defaultName: ConnectionList.newConnectionName.translated(),
            keepSessionActiveAvailable: Self.keepSessionActiveAvailable)
    }

    func beginEditing(_ profile: ConnectionProfile) {
        guard !isBusy else { return }
        editing = ProfileEditor(
            profile: profile, defaultName: profile.name, keepSessionActiveAvailable: Self.keepSessionActiveAvailable)
    }

    func save(_ profile: ConnectionProfile) {
        connections.save(profile)
        editing = nil
        // A new connection, or the module or gateway of this one may have changed.
        selectionChanged()
    }

    func delete(_ profile: ConnectionProfile) {
        let selectionMoved = connections.delete(profile)
        securityMemory.forget(for: profile)
        if profiles.isEmpty { securityMemory.forgetAnchors() }
        editing = nil
        if selectionMoved { selectionChanged() } else { persist() }
    }

    /// Opens the editor pre-filled from an `.rdp` file; the user confirms with Save.
    func importRDP(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let name = url.deletingPathExtension().lastPathComponent
            let profile = try RDPFile(contentsOf: url).makeProfile(name: name)
            editing = ProfileEditor(importing: profile, keepSessionActiveAvailable: Self.keepSessionActiveAvailable)
        } catch {
            logger.error(
                "Cannot import \(url.lastPathComponent, privacy: .private(mask: .hash)): \(error, privacy: .private)")
            alert = .rdpUnreadable
        }
    }

    // MARK: - Middleware and connection

    func refreshMiddleware() {
        let configured = selectedProfile?.pkcs11Module
        let approvals = moduleApprovals
        // The module is loaded into the client and sees the PIN (`ModuleTrust`).
        let (module, problem) = ModuleProblem.evaluate(
            configured: configured, resolved: locator.resolve(configured: configured)
        ) { moduleChecker.trust(ofModuleAt: $0, approvals: approvals) }
        moduleProblem = problem
        middleware =
            locator.installed.first { $0.modulePath == module }
            ?? module.map { .init(name: URL(filePath: $0).lastPathComponent, modulePath: $0, downloadURL: nil) }
        cards.module = middleware?.modulePath
    }

    private var moduleApprovals: ModuleApprovals {
        get { ModuleApprovals(savedIn: .standard, domain: Bundle.main.bundleIdentifier ?? "") }
        set { newValue.save(in: .standard) }
    }

    /// The user confirmed loading a module that is not from a verified publisher. The approval holds
    /// for this file only: if it changes, Distanto asks again.
    func approveModule(path: String, sha256: String) {
        logger.info("Module approved by the user: \(path, privacy: .private(mask: .hash))")
        moduleApprovals.approve(path: path, sha256: sha256)
        refreshMiddleware()
    }

    /// - Parameter confirmingCertificate: the changed computer certificate the user trusts
    ///   (`trustNewComputerCertificate`), for this attempt only.
    func connect(confirmingCertificate: String? = nil) {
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
        let executable = FreeRDPCommand.client(in: Bundle.main.bundleURL)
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
                logger.error("Cannot write the client settings: \(error, privacy: .public)")
                alert = .clientSettingsNotSaved
                return
            }
            let options = SessionOptions(defaults: .standard, question: Self.disconnectQuestion)
            do throws(FreeRDPCommand.BuildError) {
                var command = try FreeRDPCommand(
                    executable: executable, profile: profile, pkcs11Module: module,
                    config: clientConfig, askPass: PINPrompt.command(module: module), screen: .current,
                    certificateSHA1: certificate.sha1, smartCardReader: card?.reader, options: options,
                    security: security, confirmedCertificate: confirmingCertificate, displays: ConnectedDisplay.current,
                    titleBar: Self.titleBarControls)
                Self.addDebugTracing(to: &command)
                lastAttempt = (profile, security)
                session.connect(command, gateway: profile.gateway, preventSleep: options.preventSleep)
            } catch {
                logger.error("Cannot build the client command: \(String(describing: error), privacy: .public)")
                alert = AppAlert(error)
            }
        }
    }

    /// Debug builds only, to see where Kerberos (NLA) waits: `DISTANTO_KRB5_TRACE=<file>` (MIT krb5
    /// trace with times; principals and hosts, no PIN).
    static func addDebugTracing(to command: inout FreeRDPCommand) {
        #if DEBUG
            if let trace = ProcessInfo.processInfo.environment["DISTANTO_KRB5_TRACE"], !trace.isEmpty {
                command.environment["KRB5_TRACE"] = trace
            }
        #endif
    }
}

/// Texts the client shows, in the user's language.
extension AppModel {
    /// The controls in the remote desktop window's title bar.
    static var titleBarControls: TitleBarControls {
        TitleBarControls(
            scale: String(localized: "Scale of the remote desktop"),
            smaller: String(localized: "Smaller"),
            larger: String(localized: "Larger"),
            connectionScale: String(localized: "Scale When Connected"),
            log: String(localized: "Connection Log"))
    }

    /// What the remote desktop window asks when it is closed (Distanto → Settings can turn it off).
    static var disconnectQuestion: DisconnectQuestion {
        DisconnectQuestion(
            title: String(localized: "Disconnect from the remote desktop?"),
            detail: String(localized: "You can turn off this question in Distanto → Settings."),
            disconnect: String(localized: "Disconnect"),
            cancel: String(localized: "Cancel"))
    }
}

extension ConnectedDisplay {
    /// The displays connected now, the main one first.
    @MainActor static var current: [ConnectedDisplay] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            let id = number.uint32Value
            let key =
                CGDisplayIsBuiltin(id) != 0
                ? Self.builtInKey
                : Self.key(
                    vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                    serial: CGDisplaySerialNumber(id))
            return ConnectedDisplay(name: screen.localizedName, id: id, key: key)
        }
    }
}

extension ScreenMetrics {
    /// The display with the Distanto window (or the main display).
    @MainActor static var current: ScreenMetrics? {
        guard let screen = NSApp.keyWindow?.screen ?? NSScreen.main else { return nil }
        let frame = screen.visibleFrame
        return ScreenMetrics(
            visibleSize: .init(width: Int(frame.width), height: Int(frame.height)), scale: screen.backingScaleFactor)
    }
}

extension AppModel {
    /// The signature of the module found when it was checked before loading (`ModuleTrustChecker`).
    func checkedSignature(ofModuleAt path: String) -> ModuleSignature? {
        moduleChecker.checkedSignature(ofModuleAt: path)
    }

    /// The system lists the card but the middleware's PKCS#11 module does not see it.
    var cardNeedsReinsert: Bool {
        cards.pkcs11State == .noToken && !cards.certificates.isEmpty
    }
}
