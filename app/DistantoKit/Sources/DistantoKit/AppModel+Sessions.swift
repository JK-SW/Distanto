public import Foundation

// MARK: - Connections side by side

extension AppModel {
    /// The session of the connection `id`, once it was started.
    public func session(of id: UUID?) -> ConnectionSession? {
        sessions.first { $0.id == id }
    }

    /// The connections that start, wait or run.
    public var activeSessions: [ConnectionSession] { sessions.filter(\.isActive) }

    /// A connection starts, waits or runs: it must not be edited or deleted.
    public func isActive(_ profile: ConnectionProfile) -> Bool { session(of: profile.id)?.isActive == true }

    /// The one other connections wait for (`ConnectionSession.isWaiting`).
    public var signingIn: ConnectionSession? { sessions.first(where: \.isSigningIn) }

    /// The connection (its name) that uses the card before this one gets to it; `nil`: it does not wait.
    func queuedBehind(_ session: ConnectionSession) -> String? {
        if session.isWaiting { return signingIn?.profile?.name ?? "" }
        guard session.isStarting, !session.controller.isStopping, let user = self.session(of: session.cardUser),
            user.hasDesktop
        else { return nil }
        return user.profile?.name ?? ""
    }

    /// The remote desktop of `session` works with the card: connections that start now wait for it.
    private func cardUsed(by session: ConnectionSession) {
        for other in sessions where other !== session && other.isStarting && other.cardUser == nil {
            other.cardUser = session.id
        }
    }

    /// Another running connection to the same computer through the same gateway: Windows would give
    /// the second one the first one's session and end that.
    public func sameComputer(as profile: ConnectionProfile) -> ConnectionSession? {
        sessions.first { $0.id != profile.id && $0.isActive && $0.profile?.isSameComputer(as: profile) == true }
    }

    /// The user may be in the remote desktop of another connection.
    public func isBehindDesktop(_ id: UUID) -> Bool { sessions.contains { $0.id != id && $0.hasDesktop } }

    public func rowStatus(of id: UUID) -> ConnectionRowStatus? {
        guard let session = session(of: id) else { return nil }
        return ConnectionRowStatus(
            phase: session.controller.phase, stopping: session.controller.isStopping,
            waiting: queuedBehind(session) != nil,
            preparing: session.isPreparing)
    }

    /// The remote desktops with a window, in the order of the list of connections.
    public var desktops: [DesktopSwitcher.Desktop] {
        profiles.compactMap { profile in
            guard let session = session(of: profile.id), session.hasDesktop,
                let pid = session.controller.clientProcessID
            else { return nil }
            return DesktopSwitcher.Desktop(
                id: profile.id, name: FreeRDPCommand.windowName(of: profile),
                isReconnecting: session.controller.phase == .reconnecting, processID: pid)
        }
    }

    /// The buttons in the windows of the remote desktops show the current ones.
    func updateDesktops() {
        let desktops = desktops
        guard desktops != shownDesktops else { return }
        shownDesktops = desktops
        for session in sessions where session.hasDesktop {
            session.controller.show(desktops: desktops, own: session.id)
        }
    }

    /// A button in a remote desktop's window.
    private func show(_ request: DesktopSwitcher.Request) {
        switch request {
        case .desktop(let id, let token):
            // On macOS the client already brought the other one forward.
            if !token.isEmpty { session(of: id)?.controller.activate(token: token) }
        case .mainWindow(let token):
            cards.checkAgainDuringConnection()
            onShowMainWindow?(token)
        }
    }

    /// Something is open over the main window that must not disappear with it.
    public var isMainWindowInUse: Bool {
        editing != nil || isImportingRDP || alert != nil || askingToDelete != nil
    }

    /// Show Desktop on the selected connection's page.
    public func openSelectedDesktop() {
        if let id = selectedDesktop { onOpenDesktop?(id) }
    }

    /// A double click on the connection in the list: shows its remote desktop, or connects.
    public func open(_ id: UUID) {
        select(id)
        guard selectedProfile?.id == id else { return }
        if session(of: id)?.isActive == true {
            openSelectedDesktop()
        } else if isReadyToConnect, !isPreparingConnection {
            connect()
        }
    }

    /// Linux: the window of the connection's remote desktop comes forward with the token from the
    /// window the user clicked in (`DesktopSwitcher.activation`).
    public func activateDesktop(_ id: UUID, token: String) {
        session(of: id)?.controller.activate(token: token)
    }

    // MARK: Starting

    /// The session of the connection `id`, made the first time.
    func makeSession(for id: UUID) -> ConnectionSession {
        if let session = session(of: id) { return session }
        let controller = SessionController(platform: sessionPlatform)
        let session = ConnectionSession(id: id, controller: controller)
        controller.logsInUse = { [weak self, weak controller] in
            Set(self?.sessions.compactMap { $0.controller === controller ? nil : $0.controller.logFileURL } ?? [])
        }
        controller.onConnected = { [weak self, weak session] in
            if let session { self?.connected(session) }
        }
        controller.onEnded = { [weak self, weak session] end in
            if let session { self?.ended(session, end) }
        }
        controller.onPhaseChange = { [weak self, weak controller] in
            self?.updateDesktops()
            // Also after a reconnection: the card works.
            if controller?.phase == .connected { self?.cards.checkAgainDuringConnection() }
        }
        controller.onCardUsed = { [weak self, weak session] in
            if let session { self?.cardUsed(by: session) }
        }
        controller.onShowLog = { [weak self] in
            self?.select(id)  // the log window shows the selected connection's
            self?.onShowLog?()
        }
        controller.onShow = { [weak self] in self?.show($0) }
        session.onCancelled = { [weak self] in
            self?.queue.removeAll { $0 == id }
            self?.refreshMiddleware()  // the cards of the selected connection again
            self?.startNext()
        }
        sessions.append(session)
        return session
    }

    /// Starts the next waiting connection once none signs in: they share the card, and two PIN
    /// dialogs at once would be confusing.
    /// - Parameter desktop: the connection that just signed in; its Windows reads the card now.
    func startNext(after desktop: UUID? = nil) {
        while !isEnding, signingIn == nil, !queue.isEmpty {
            // Cancelled or deleted meanwhile: the next one.
            guard let session = session(of: queue.removeFirst()), let start = session.waiting else { continue }
            session.waiting = nil
            session.cardUser = start.hadToWait ? desktop : nil
            session.preparing = start.profile
            session.preparation = Task { [weak self, weak session] in
                let preparation = await start.prepare()
                guard !Task.isCancelled, let self, let session else { return }
                session.preparation = nil
                session.preparing = nil
                refreshMiddleware()  // the cards of the selected connection again
                launch(session, start, preparation)
                startNext()
            }
        }
    }

    private func launch(
        _ session: ConnectionSession, _ start: ConnectionSession.Waiting, _ preparation: ConnectionSession.Preparation
    ) {
        // The user may be elsewhere by now: it waited, or the window hides behind another desktop.
        let mayBeAway = start.hadToWait || isBehindDesktop(session.id)
        switch preparation {
        case .ready(let prepared):
            session.lastAttempt = (prepared.profile, prepared.security)
            session.controller.connect(
                prepared.command, gateway: prepared.profile.gateway, preventSleep: prepared.preventSleep)
        case .noCard where mayBeAway:
            // The card went meanwhile: said on its page. No security was tried.
            session.lastAttempt = (start.profile, .rdpOnly)
            session.controller.fail(.noCertificate, "no card to sign in with when its turn came")
        case .refused where mayBeAway:
            // Its page or an alert says why, but the window may be hidden behind the remote desktop.
            select(session.id)
            onShowMainWindow?("")
        case .noCard, .refused:
            break  // the window shows why
        }
    }

    /// Starts the connection, or lets it wait for the one that signs in now.
    func start(
        _ session: ConnectionSession, _ profile: ConnectionProfile,
        prepare: @escaping @MainActor () async -> ConnectionSession.Preparation
    ) {
        guard !isEnding else { return }
        session.waiting = .init(profile: profile, prepare: prepare)
        queue.removeAll { $0 == session.id }  // cancelled and started again
        queue.append(session.id)
        startNext()
        session.waiting?.hadToWait = true
    }

    private func connected(_ session: ConnectionSession) {
        session.reachedDesktop = true
        if let gateway = session.lastAttempt?.profile.gateway { gatewayAnswered(gateway) }
        donation.recordSuccessfulConnection()
        rememberNegotiatedSecurity(of: session)
        onDesktopShown?(session.id)
        startNext(after: session.id)
    }

    private func ended(_ session: ConnectionSession, _ end: SessionEnd) {
        defer { session.reachedDesktop = false }
        updateDesktops()
        onClientEnded?(session.id, end)
        securityOutcome(end, of: session)
        cardNotFound = cardNotFound || end == .failed(.noCertificate)
        // The card is checked only once no connection uses it.
        if !sessions.contains(where: \.controller.isRunning) {
            cards.connectionEnded(cardNotFound: cardNotFound)
            cardNotFound = false
        }
        // Only after a normal disconnect from a working session, never after an error.
        if session.reachedDesktop, end == .closedByUser, donation.isDue() { offerDonation() }
        // After an error the gateway may be the reason; a normal end needs no check. Not after
        // "gateway unreachable": the port may answer while HTTPS fails (e.g. a middlebox that
        // resets TLS), and the check would clear the error the user has just been shown.
        if session.id == selectedProfile?.id, end != .closedByUser, end != .failed(.gatewayUnreachable) {
            checkGateway(force: true)
        }
        startNext()
    }

    /// Ends every connection and starts no other (quitting the app).
    public func stopAll() {
        isEnding = true
        queue = []
        activeSessions.forEach { $0.stop() }
    }
}

extension ConnectionProfile {
    /// The same computer (its address; 3389 is the usual port) through the same gateway.
    func isSameComputer(as other: ConnectionProfile) -> Bool {
        computer.host == other.computer.host && (computer.port ?? 3389) == (other.computer.port ?? 3389)
            && gateway?.host == other.gateway?.host && (gateway?.port ?? 443) == (other.gateway?.port ?? 443)
    }
}
