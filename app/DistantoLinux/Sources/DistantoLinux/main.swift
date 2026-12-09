internal import CAdw
import DistantoKit
import Foundation

// The app's executable also runs its helper processes (as on macOS): the card check, which may
// hang in the card's driver and is then stopped with its process group, and the PIN dialog.
let arguments = Array(CommandLine.arguments.dropFirst())
// A closed pipe or socket makes a write fail instead of ending the process: the card check's and the
// PIN dialog's answer nobody reads any more (the app stopped waiting, the client ended), the app's
// log on standard error (journald restarted, a terminal's pipe closed). The client ignores it too.
signal(SIGPIPE, SIG_IGN)

/// Ends the process without running the libraries' clean-up (`exit` would): a thread may still be in
/// pcsc-lite (the app's card watch) or in the card's module (it may leave a thread running), whose
/// clean-up (pcsc-lite 2.5, Fedora) frees what that thread uses – the app crashed when it quit (smoke
/// test 2026-12-09). Only the output is flushed here; the app saves its preferences before (the smoke
/// test deletes its own).
func quitApp(_ status: Int32) -> Never {
    fflush(nil)
    _exit(status)
}

if arguments.first == CardMonitor.checkArgument {
    _ = distanto_disable_core_dumps()  // the card's module is loaded (the PIN dialog: `PINWindow`)
}
if arguments.first == CardMonitor.checkArgument, let module = arguments.dropFirst().first {
    setpgid(0, 0)
    // The card's driver may write to the output too: only the result goes there.
    let output = ReservedOutput.reserve()
    // No system store lists the card's certificates (as on macOS): the check reads them too.
    // The app may have stopped waiting (quit, a newer check): then nobody reads it.
    try? output.write(contentsOf: Data((PKCS11CardReading.read(module: module).encoded + "\n").utf8))
    quitApp(0)
}
if arguments.first == LinuxPaths.versionArgument {
    print("Distanto \(LinuxPaths.version)")
    exit(0)
}
if arguments.first == LinuxPaths.askPassArgument {
    PINWindow.run(arguments: Array(arguments.dropFirst()))
}

@MainActor
enum App {
    static var model: AppModel?
    static var window: MainWindow?

    /// The window, created the first time; brought forward.
    static func present(in application: UnsafeMutablePointer<AdwApplication>?) -> AppModel {
        let model = model ?? AppModel(platform: .linux)
        self.model = model
        let window = window ?? MainWindow(model: model)
        self.window = window
        window.present(in: application)
        #if DEBUG
            SmokeRunner.startIfAsked(
                model: model, deleteStoredPIN: { SmokePINStore.delete(certificate: $0) }, quit: { quitApp($0) })
        #endif
        return model
    }
}

let activate: @convention(c) (UnsafeMutablePointer<AdwApplication>?, gpointer?) -> Void = { application, _ in
    MainActor.assumeIsolated { _ = App.present(in: application) }
}
// Files opened with the app (the menu entry's %U: double-click, Open With), also when it already
// runs: the first one, as Import does (the editor holds one connection).
let openFiles:
    @convention(c) (
        UnsafeMutablePointer<AdwApplication>?, UnsafeMutablePointer<OpaquePointer?>?, gint, UnsafePointer<gchar>?,
        gpointer?
    ) -> Void = { application, files, count, _, _ in
        MainActor.assumeIsolated {
            let model = App.present(in: application)
            guard let files, count > 0, let file = files[0] else { return }
            if let path = g_file_get_path(file) {
                defer { g_free(path) }
                model.open(rdpFile: URL(filePath: String(cString: path)))
            } else {
                let name = g_file_get_basename(file)
                defer { g_free(name) }
                model.openRDPFile(notLocalNamed: name.map { String(cString: $0) } ?? "")
            }
        }
    }

MainLoop.attachMainQueue()
// Foundation on Linux does not save preferences by itself (`LinuxPaths.savePreferences`).
g_timeout_add_seconds(
    1,
    { _ in
        LinuxPaths.savePreferences()
        return 1  // G_SOURCE_CONTINUE
    }, nil)
// One instance: starting the app again brings its window forward.
let application = adw_application_new(LinuxPaths.applicationID, G_APPLICATION_HANDLES_OPEN)
g_signal_connect_data(
    application, "activate", unsafeBitCast(activate, to: GCallback.self), nil, nil, GConnectFlags(rawValue: 0))
g_signal_connect_data(
    application, "open", unsafeBitCast(openFiles, to: GCallback.self), nil, nil, GConnectFlags(rawValue: 0))
// Ended by the session (logging out), `kill` or Ctrl+C: as when quit, so the preferences are saved.
for signal in [SIGTERM, SIGINT, SIGHUP] {
    g_unix_signal_add(
        signal,
        { _ in
            g_application_quit(g_application_get_default())
            return 0  // G_SOURCE_REMOVE
        }, nil)
}
let status = g_application_run(cast(application), CommandLine.argc, CommandLine.unsafeArgv)
LinuxPaths.savePreferences()
quitApp(status)
