import DistantoKit
import OSLog
import SwiftUI

/// Entry point: the same executable is the app and, when FreeRDP starts it with `--askpass`,
/// the PIN dialog (see `PINPrompt`).
@main
@MainActor
enum Main {
    static func main() {
        #if DEBUG
            // Screenshots of the user guides are taken in light mode (scripts/screenshots.sh).
            if ProcessInfo.processInfo.environment["DISTANTO_APPEARANCE"] == "light" {
                NSApplication.shared.appearance = NSAppearance(named: .aqua)
            }
        #endif
        let arguments = CommandLine.arguments.dropFirst()
        if arguments.first == PINPrompt.argument {
            PINPrompt.run(arguments: Array(arguments.dropFirst()))
        } else if let check = CardCheckRequest(arguments: Array(arguments)) {
            // Separate short-lived process: the middleware is loaded fresh and never stays in the app.
            // Its own process group: if the card driver hangs, Distanto stops it together with any
            // process the driver started (`CardMonitor.check`).
            setpgid(0, 0)
            // The card's driver may write to the output too: only the result goes there.
            let output = ReservedOutput.reserve()
            // The app may have stopped waiting (quit, a newer check): SIGPIPE then ends this process quietly.
            try? output.write(contentsOf: Data((check.run() + "\n").utf8))
            // Not `exit`: a thread of the card's module may still run, and the libraries' cleanup would
            // free what it uses.
            _exit(0)
        } else {
            if let running = SingleInstance.otherInstance() {
                // A second copy (another location, `open -n`) would share the log files, the
                // connections and the PIN dialog's notifications with the first one.
                SingleInstance.reopen(running)
                exit(0)
            }
            // Before the model reads the connections and preferences.
            RenameTakeover.run()
            DistantoApp.main()
        }
    }
}

struct DistantoApp: App {
    @State private var model = AppModel(platform: .mac)
    @State private var updater = Updater()
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Distanto", id: WindowID.main) {
            ContentView()
                .environment(model)
                .onAppear {
                    delegate.model = model
                    model.updateStatus = { [updater] in updater.diagnostics }
                    #if DEBUG
                        SmokeRunner.startIfAsked(
                            model: model, windowID: { SmokeWindow.id(ofProcess: $0) },
                            deleteStoredPIN: { SmokePINStore.delete(certificate: $0) }, quit: { exit($0) })
                    #endif
                }
                // The window's default is also its smallest size (the toolbar adds 52 points): it fits
                // the usual content; when several long notices show together, it scrolls.
                .frame(minWidth: 760, minHeight: 428)
        }
        .defaultSize(width: 760, height: 480)
        .windowResizability(.contentMinSize)
        .commands {
            // Shows the connections again after the sidebar was dragged closed.
            SidebarCommands()
            CommandGroup(replacing: .appInfo) {
                OpenWindowButton(title: AppCommand.about.title, id: WindowID.about)
                if updater.isAvailable {
                    Button(shared: AppCommand.checkForUpdates.title) { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
            }
            CommandGroup(replacing: .newItem) {
                // A new or imported connection would become the selected one while another runs.
                Button(shared: ConnectionCommand.newConnection.title) { model.beginNewProfile() }
                    .keyboardShortcut("n")
                    .disabled(model.isBusy)
                Button(shared: ConnectionCommand.importRDPFile.title) { model.isImportingRDP = true }
                    .keyboardShortcut("o")
                    .disabled(model.isBusy)
            }
            CommandGroup(replacing: .help) {
                Link(destination: ProjectLinks.userGuide(language: Bundle.main.preferredLocalizations.first)) {
                    Text(shared: AppCommand.userGuide.title)
                }
                // No shortcut: ⌘? (⌘⇧/) belongs to the system's Help menu search.
                OpenWindowButton(title: AppCommand.keyboardShortcuts.title, id: WindowID.shortcuts)
            }
            CommandGroup(after: .windowArrangement) {
                OpenWindowButton(title: LogWindow.title, id: WindowID.log)
                    .keyboardShortcut("l", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView(updater: updater)
        }

        Window(Text(shared: ClientShortcut.title), id: WindowID.shortcuts) {
            KeyboardShortcutsView()
        }
        .windowResizability(.contentSize)

        Window(Text(shared: AboutDistanto.title), id: WindowID.about) {
            AboutView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        Window(Text(shared: LogWindow.title), id: WindowID.log) {
            LogView()
                .environment(model)
                .frame(minWidth: 600, minHeight: 300)
        }
        .defaultSize(width: 800, height: 450)
    }
}

enum WindowID {
    static let main = "main"
    static let log = "log"
    static let about = "about"
    static let shortcuts = "shortcuts"
}

private struct OpenWindowButton: View {
    let title: LocalizedText
    let id: String
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(shared: title) { openWindow(id: id) }
    }
}

/// One Distanto per user session; the clients it started never outlive it (`InstancePolicy`).
@MainActor
enum SingleInstance {
    private static let logger = Logger(subsystem: "io.github.jk-sw.distanto", category: "app")

    private static func running(_ bundleIdentifier: String) -> [(app: NSRunningApplication, info: RunningInstance)] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { !$0.isTerminated }
            .map { app in
                let info = RunningInstance(
                    pid: app.processIdentifier, isRegularApp: app.activationPolicy == .regular, bundleURL: app.bundleURL
                )
                return (app, info)
            }
    }

    static func otherInstance() -> NSRunningApplication? {
        guard let identifier = Bundle.main.bundleIdentifier else { return nil }
        let candidates = running(identifier)
        let other = InstancePolicy.otherInstance(
            among: candidates.map(\.info), current: NSRunningApplication.current.processIdentifier)
        return candidates.first { $0.info.pid == other?.pid }?.app
    }

    /// Brings the running Distanto forward as if it was opened again (its window reappears even
    /// when closed). A plain `activate()` from a process that is not active is ignored.
    static func reopen(_ running: NSRunningApplication) {
        guard let url = running.bundleURL else { return }
        let done = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
            done.signal()
        }
        _ = done.wait(timeout: .now() + 5)
    }

    /// Ends this app's clients left running after it crashed or was force quit: there is only one
    /// Distanto, so none of them belongs to a running app. They hold the redirected card.
    static func endOrphanedClients() {
        let app = Bundle.main.bundleURL
        guard let identifier = Bundle(url: FreeRDPCommand.clientApp(in: app))?.bundleIdentifier else { return }
        let clients = running(identifier)
        for orphan in InstancePolicy.orphanedClients(among: clients.map(\.info), app: app) {
            guard let client = clients.first(where: { $0.info.pid == orphan.pid })?.app else { continue }
            let pid = orphan.pid
            logger.error("Ending a client left running (pid \(pid))")
            Task {
                await ClientStop.run(
                    connected: true,
                    terminate: { kill(pid, SIGTERM) },
                    isRunning: { !client.isTerminated },
                    kill: { kill(pid, SIGKILL) })
            }
        }
    }
}

/// Asks before quitting while a connection is open, and ends that connection then – a client
/// left running without the app would have no status, log or PIN dialog guard.
///
/// The client runs as an agent app without a Dock icon, so Distanto stands for the connection
/// and shows one window at a time (see `SessionWindowPolicy`).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel? {
        didSet {
            model?.onDesktopShown = { [weak self] in self?.desktopShown() }
            model?.onClientEnded = { [weak self] in self?.clientEnded() }
            model?.onShowLog = { [weak self] in self?.showLog() }
            followSession()
            openFiles()
        }
    }
    private var windows = SessionWindowPolicy()
    /// The log window is being opened from the remote desktop's title bar (`showLog`): until it
    /// becomes the key window, or a few seconds pass (the latest request counts).
    private var openingLog: Int?
    private let reconnectNotice = ReconnectNotice()
    /// Quitting waits for the client to end (`applicationShouldTerminate`).
    private var quit = PendingQuit()
    /// `.rdp` files opened with the app; when they started it, they wait for the main window's model.
    private var openedFiles: [URL] = []

    private var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }
    }

    private func desktopShown() {
        windows.desktopShown()
        mainWindow?.orderOut(nil)
        // The client never activates itself (agent app).
        showDesktop()
    }

    /// Shows the reconnect notice while the session phase says so (re-registers after each change).
    private func followSession() {
        guard let session = model?.session else { return }
        let showsNotice = withObservationTracking {
            windows.showsReconnectNotice(phase: session.phase)
        } onChange: { [weak self] in
            Task { @MainActor in self?.followSession() }
        }
        if showsNotice {
            reconnectNotice.show(session: session)
        } else {
            reconnectNotice.hide()
        }
    }

    private func clientEnded() {
        if quit.isWaiting {
            finishQuit()
            return
        }
        guard windows.sessionEnded() else { return }
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// The log button in the remote desktop window's title bar: the client let Distanto come
    /// forward (it was the active app), and the log window keeps it there (`forwardActivation`).
    private func showLog() {
        // SwiftUI may show the window only after the activation: until then it must not go back
        // to the remote desktop (`forwardActivation`).
        let request = (openingLog ?? 0) + 1
        openingLog = request
        model?.openLogWindow?()
        NSApp.activate()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if self?.openingLog == request { self?.openingLog = nil }
        }
    }

    /// The log window came forward: activation follows the usual rules again.
    @objc private func windowBecameKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
            window.identifier?.rawValue.hasPrefix(WindowID.log) == true
        else { return }
        openingLog = nil
    }

    private func showDesktop() {
        guard windows.isShowingDesktop, let client = model?.session.clientApplication else { return }
        NSApp.yieldActivation(to: client)
        client.activate()
    }

    func applicationDidFinishLaunching(_: Notification) {
        SingleInstance.endOrphanedClients()
        // Windows become key on the main thread.
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowBecameKey(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
    }

    func applicationDidBecomeActive(_: Notification) {
        // Only an active app can hand over activation, so this waits until the activation has
        // finished (next run loop turn).
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.forwardActivation() }
        }
    }

    /// Dock or app switcher while connected: the user wants the remote desktop.
    private func forwardActivation() {
        guard openingLog == nil else { return }
        // The reconnect notice stays over the desktop; it is not a Distanto window to keep in front.
        let windowVisible = NSApp.windows.contains {
            $0.isVisible && ($0.canBecomeMain || $0.canBecomeKey) && $0 !== reconnectNotice.window
        }
        if windows.forwardsActivation(windowVisible: windowVisible, modalOpen: NSApp.modalWindow != nil) {
            showDesktop()
        }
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
        if model.isBusy {
            // Over the remote desktop the main window would stay hidden (`forwardActivation`), or stay
            // in front of it afterwards: a modal alert, then the desktop again.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.cannotOpenDuringConnection() }
            }
            return
        }
        if let mainWindow {
            mainWindow.makeKeyAndOrderFront(nil)
        } else {
            model.openMainWindow?()
        }
        NSApp.activate()
        model.open(rdpFile: file)
    }

    private func cannotOpenDuringConnection() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = AppAlert.rdpDuringConnection.title.translated()
        alert.informativeText = AppAlert.rdpDuringConnection.message.translated()
        alert.runModal()
        showDesktop()
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        switch windows.reopen(isActive: NSApp.isActive) {
        case .standard: return true
        case .showDesktop: showDesktop()
        case .nothing: break
        }
        return false
    }

    @objc private func disconnect() {
        model?.session.stop()
    }

    func applicationDockMenu(_: NSApplication) -> NSMenu? {
        guard windows.isShowingDesktop else { return nil }
        let menu = NSMenu()
        let item = NSMenuItem(
            title: SessionButton.disconnect.title.translated(), action: #selector(disconnect), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        let session = model?.session
        switch quit.decide(sessionRunning: session?.isRunning == true) {
        case .quitNow: return .terminateNow
        case .keepWaiting: return .terminateLater  // e.g. logout while waiting for the client
        case .ask: break
        }
        guard let session else { return .terminateNow }
        // E.g. Quit in the Dock menu while the remote desktop is in front.
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = QuitQuestion.title.translated()
        alert.informativeText = QuitQuestion.message.translated()
        alert.addButton(withTitle: QuitQuestion.quit.translated())
        alert.addButton(withTitle: QuitQuestion.cancel.translated())
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        let connected = session.phase?.hasDesktop == true
        session.stop()
        guard session.isRunning else { return .terminateNow }  // only the gateway check ran
        // The client is killed if it does not quit in time; the deadline is a last resort.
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
