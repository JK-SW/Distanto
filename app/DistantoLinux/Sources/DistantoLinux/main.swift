internal import CAdw
import DistantoKit
import Foundation

// The app's executable also runs its helper processes (as on macOS): the card check, which may
// hang in the card's driver and is then stopped with its process group, and the PIN dialog.
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == CardMonitor.checkArgument, let module = arguments.dropFirst().first {
    setpgid(0, 0)
    // No system store lists the card's certificates (as on macOS): the check reads them too.
    print(PKCS11CardReading.read(module: module).encoded)
    exit(0)
}
if arguments.first == LinuxPaths.askPassArgument {
    exit(1)  // the PIN dialog follows in a later step: until then no PIN, and the client gives up
}

@MainActor
enum App {
    static var model: AppModel?
    static var window: MainWindow?
}

let activate: @convention(c) (UnsafeMutablePointer<AdwApplication>?, gpointer?) -> Void = { application, _ in
    MainActor.assumeIsolated {
        let model = App.model ?? AppModel(platform: .linux)
        App.model = model
        let window = App.window ?? MainWindow(model: model)
        App.window = window
        window.present(in: application)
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
let application = adw_application_new(LinuxPaths.applicationID, G_APPLICATION_DEFAULT_FLAGS)
g_signal_connect_data(
    application, "activate", unsafeBitCast(activate, to: GCallback.self), nil, nil, GConnectFlags(rawValue: 0))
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
exit(status)
