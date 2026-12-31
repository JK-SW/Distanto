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
                Button(shared: ConnectionCommand.newConnection.title) {
                    model.onShowMainWindow?("")  // the editor is its sheet; it may be hidden behind a desktop
                    model.beginNewProfile()
                }
                .keyboardShortcut("n")
                Button(shared: ConnectionCommand.importRDPFile.title) {
                    model.onShowMainWindow?("")
                    model.isImportingRDP = true
                }
                .keyboardShortcut("o")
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
