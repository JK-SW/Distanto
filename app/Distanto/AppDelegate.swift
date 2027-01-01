import AppKit
import DistantoKit

/// Asks before quitting while connections are open, and ends them then – a client left running
/// without the app would have no status, log or PIN dialog guard.
///
/// The clients run as agent apps without a Dock icon, so Distanto stands for them: its window hides
/// behind the remote desktops, and the Dock icon and the app switcher bring the one used last
/// forward (see `SessionWindowPolicy`).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel? {
        didSet {
            model?.onDesktopShown = { [weak self] in self?.desktopShown($0) }
            model?.onClientEnded = { [weak self] in self?.clientEnded($0, $1) }
            model?.onShowLog = { [weak self] in self?.showLog() }
            // The client let Distanto come forward; macOS needs no token.
            model?.onShowMainWindow = { [weak self] _ in self?.showMainWindow() }
            model?.onOpenDesktop = { [weak self] in self?.showDesktop($0) }
            followSessions()
            openFiles()
        }
    }
    private var windows = SessionWindowPolicy()
    /// One of Distanto's windows is being opened from a remote desktop's title bar: until it becomes
    /// the key window, or a few seconds pass (the latest request counts).
    private var openingWindow: Int?
    /// The remote desktop on its way forward while Distanto is not active yet: it gets the activation
    /// even with one of Distanto's windows open (`forwardActivation`), until a few seconds pass.
    private var openingDesktop: (id: UUID, until: ContinuousClock.Instant)?
    /// A remote desktop ended and the next one waits for the focus (`SessionWindowPolicy.handOverDelay`):
    /// until then Distanto brings none forward. The latest one counts.
    private var handOver: HandOver?
    /// Over each remote desktop that reconnects.
    private var reconnectNotices: [UUID: ReconnectNotice] = [:]
    /// Quitting waits for the clients to end (`applicationShouldTerminate`).
    private var quit = PendingQuit()
    /// `.rdp` files opened with the app; when they started it, they wait for the main window's model.
    private var openedFiles: [URL] = []

    private var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }
    }

    func applicationDidFinishLaunching(_: Notification) {
        SingleInstance.endOrphanedClients()
        // Windows become key on the main thread.
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowBecameKey(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appActivated(_:)), name: NSWorkspace.didActivateApplicationNotification,
            object: nil)
    }

    // MARK: Remote desktops

    private func desktopShown(_ id: UUID) {
        windows.desktopAppeared(id)
        // The user is editing a connection: the desktop waits behind (Show Desktop).
        guard let model, !model.isMainWindowInUse else { return }
        // The client never activates itself (agent app), and only an active app can hand over the
        // activation: the user may be in another remote desktop (else also `forwardActivation`). It
        // counts as used once it comes forward (`appActivated`).
        NSApp.activate()
        showDesktop(id)
        hideMainWindow()
        // Already in front (its own dialog was): no activation follows.
        if model.session(of: id)?.controller.clientApplication?.isActive == true { windows.desktopUsed(id) }
    }

    private func showDesktop(_ id: UUID) {
        guard let client = model?.session(of: id)?.controller.clientApplication else { return }
        // Only an active app can hand over the activation; else again once it is.
        openingDesktop = NSApp.isActive ? nil : (id, .now + .seconds(5))
        NSApp.yieldActivation(to: client)
        client.activate()
    }

    private func showCurrentDesktop() {
        if let id = windows.desktopToShow { showDesktop(id) }
    }

    /// A remote desktop came forward, however the user got to it (its window, another desktop's
    /// title bar, Mission Control): the Dock icon stands for it from now on.
    @objc private func appActivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        guard let id = model?.desktops.first(where: { $0.processID == app.processIdentifier })?.id else {
            if app == .current {
                handOver?.distantoActivated(at: .now)
            } else {
                handOver?.otherAppActivated(at: .now)
            }
            return
        }
        openingDesktop = nil
        windows.desktopUsed(id)
        hideMainWindow()
    }

    private func hideMainWindow() {
        guard SessionWindowPolicy.hidesMainWindow(editing: model?.isMainWindowInUse == true) else { return }
        mainWindow?.orderOut(nil)
    }

    /// Shows the reconnect notices while the sessions' phases say so (re-registers after each change).
    private func followSessions() {
        guard let model else { return }
        let reconnecting = withObservationTracking {
            model.sessions.filter { windows.showsReconnectNotice(for: $0.id, phase: $0.controller.phase) }
        } onChange: { [weak self] in
            Task { @MainActor in self?.followSessions() }
        }
        for (id, notice) in reconnectNotices where !reconnecting.contains(where: { $0.id == id }) {
            notice.hide()
            reconnectNotices[id] = nil
        }
        for session in reconnecting where reconnectNotices[session.id] == nil {
            let notice = ReconnectNotice()
            notice.show(session: session.controller)
            reconnectNotices[session.id] = notice
        }
    }

    private func clientEnded(_ id: UUID, _ end: SessionEnd) {
        if quit.isWaiting {
            if !isRunning { finishQuit() }
            return
        }
        let failed = if case .failed = end { true } else { false }
        switch windows.sessionEnded(id, failed: failed, usingDistanto: usingDistanto) {
        case .nothing: break
        case .mainWindow:
            // It comes back for this connection: its page says what happened.
            if failed, mainWindow?.isVisible != true { model?.select(id) }
            showMainWindow()
        case .desktop(let next):
            let started = HandOver(to: next, ended: .now)
            handOver = started
            Task { [weak self] in
                try? await Task.sleep(for: SessionWindowPolicy.handOverDelay)
                guard let self, let handOver, handOver.ended == started.ended else { return }
                self.handOver = nil
                finish(handOver)
            }
        }
    }

    private func finish(_ handOver: HandOver) {
        // After the question before quitting, `applicationShouldTerminate` goes on.
        guard !quit.isWaiting, NSApp.modalWindow == nil else { return }
        guard windows.handsOver(to: handOver.desktop, front: front(after: handOver)) else {
            // Distanto came forward meanwhile (Dock, a desktop chosen in its menu).
            if NSApp.isActive { forwardActivation() }
            return
        }
        // Only an active app can hand over the activation (also `forwardActivation`).
        NSApp.activate()
        showDesktop(handOver.desktop)
    }

    private func front(after handOver: HandOver) -> SessionWindowPolicy.Front {
        if model?.session(of: handOver.desktop)?.controller.clientApplication?.isActive == true { return .next }
        if openingWindow != nil || (handOver.userChoseDistanto && usingDistanto) { return .distanto }
        return handOver.userChoseApp && !NSApp.isActive ? .chosenApp : .other
    }

    /// The user is in one of Distanto's own windows.
    private var usingDistanto: Bool { NSApp.isActive && isWindowVisible }

    // MARK: Distanto's windows

    private func showMainWindow() {
        openingDesktop = nil
        handOver = nil  // the next remote desktop would cover it
        if let mainWindow {
            if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
            mainWindow.makeKeyAndOrderFront(nil)
        } else {
            willOpenWindow()
            model?.openMainWindow?()
        }
        NSApp.activate()
    }

    /// The log button in a remote desktop window's title bar: the client let Distanto come forward
    /// (it was the active app), and the log window keeps it there (`forwardActivation`).
    private func showLog() {
        handOver = nil
        willOpenWindow()
        model?.openLogWindow?()
        NSApp.activate()
    }

    /// SwiftUI may show the window only after the activation: until then it must not go back to the
    /// remote desktop (`forwardActivation`).
    private func willOpenWindow() {
        openingDesktop = nil
        let request = (openingWindow ?? 0) + 1
        openingWindow = request
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if self?.openingWindow == request { self?.openingWindow = nil }
        }
    }

    /// The window came forward: activation follows the usual rules again.
    @objc private func windowBecameKey(_ notification: Notification) {
        guard let identifier = (notification.object as? NSWindow)?.identifier?.rawValue,
            identifier.hasPrefix(WindowID.log) || identifier.hasPrefix(WindowID.main)
        else { return }
        openingWindow = nil
    }

    func applicationDidBecomeActive(_: Notification) {
        // Only an active app can hand over activation, so this waits until the activation has
        // finished (next run loop turn).
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.forwardActivation() }
        }
    }

    /// One of Distanto's own windows is open. The reconnect notices stay over the desktops; they are
    /// not windows to keep in front.
    private var isWindowVisible: Bool {
        let notices = reconnectNotices.values.compactMap(\.window)
        return NSApp.windows.contains { window in
            window.isVisible && (window.canBecomeMain || window.canBecomeKey) && !notices.contains { $0 === window }
        }
    }

    /// Dock or app switcher while connected: the user wants the remote desktop.
    private func forwardActivation() {
        guard openingWindow == nil, handOver == nil else { return }
        if let desktop = openingDesktop, NSApp.modalWindow == nil {
            openingDesktop = nil
            if desktop.until > .now { return showDesktop(desktop.id) }
        }
        if windows.forwardsActivation(windowVisible: isWindowVisible, modalOpen: NSApp.modalWindow != nil) {
            showCurrentDesktop()
        }
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        switch windows.reopen(isActive: NSApp.isActive) {
        case .standard: return true
        case .showDesktop: if handOver == nil { showCurrentDesktop() }
        case .nothing: break
        }
        return false
    }

    /// Finder (double-click, Open With): the first file, as Import does (the editor holds one
    /// connection), in the main window, which comes forward.
    func application(_: NSApplication, open urls: [URL]) {
        openedFiles = urls
        openFiles()
    }

    private func openFiles() {
        guard let model, let file = openedFiles.first else { return }
        openedFiles = []
        showMainWindow()
        model.open(rdpFile: file)
    }

    // MARK: Dock menu

    /// The remote desktops (the one used last marked), Distanto's window and Disconnect for each.
    func applicationDockMenu(_: NSApplication) -> NSMenu? {
        guard windows.isShowingDesktop, let model else { return nil }
        let menu = NSMenu()
        let desktops = model.desktops
        if desktops.count > 1 {
            for desktop in desktops {
                let item = item(desktop.name, #selector(showDesktopChosen(_:)), desktop.id)
                item.state = desktop.id == windows.lastUsed ? .on : .off
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }
        menu.addItem(item(WindowCommand.showDistanto.translated(), #selector(showDistantoChosen), nil))
        menu.addItem(.separator())
        for desktop in desktops {
            let title = desktops.count > 1 ? WindowCommand.disconnect(desktop.name) : SessionButton.disconnect.title
            menu.addItem(item(title.translated(), #selector(disconnectChosen(_:)), desktop.id))
        }
        return menu
    }

    private func item(_ title: String, _ action: Selector, _ id: UUID?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = id
        return item
    }

    @objc private func showDesktopChosen(_ item: NSMenuItem) {
        guard let id = item.representedObject as? UUID else { return }
        // Only an active app can hand over the activation (`forwardActivation`).
        windows.desktopUsed(id)
        NSApp.activate()
        showDesktop(id)
    }

    @objc private func showDistantoChosen() { showMainWindow() }

    @objc private func disconnectChosen(_ item: NSMenuItem) {
        model?.session(of: item.representedObject as? UUID)?.stop()
    }

    // MARK: Quitting

    private var isRunning: Bool { model?.sessions.contains { $0.controller.isRunning } == true }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        switch quit.decide(sessionRunning: isRunning) {
        case .quitNow: return .terminateNow
        case .keepWaiting: return .terminateLater  // e.g. logout while waiting for the clients
        case .ask: break
        }
        guard let model else { return .terminateNow }
        // E.g. Quit in the Dock menu while a remote desktop is in front.
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = QuitQuestion.title.translated()
        alert.informativeText = QuitQuestion.message(connections: model.activeSessions.count).translated()
        alert.addButton(withTitle: QuitQuestion.quit.translated())
        alert.addButton(withTitle: QuitQuestion.cancel.translated())
        guard alert.runModal() == .alertFirstButtonReturn else {
            // Back to the remote desktop, also when the one in front ended behind the question.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { if NSApp.isActive { self?.forwardActivation() } }
            }
            return .terminateCancel
        }
        let connected = model.sessions.contains(where: \.hasDesktop)
        model.stopAll()
        guard isRunning else { return .terminateNow }  // only the gateway check ran
        // A client is killed if it does not quit in time; the deadline is a last resort.
        quit.begin()
        Task { [weak self] in
            try? await Task.sleep(for: ClientStop.quitDeadline(connected: connected))
            self?.finishQuit()
        }
        return .terminateLater
    }

    private func finishQuit() {
        if quit.finish() { NSApp.reply(toApplicationShouldTerminate: true) }
    }
}
