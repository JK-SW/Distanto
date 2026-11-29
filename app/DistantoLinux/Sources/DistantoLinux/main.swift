internal import CAdw
import DistantoKit
import Foundation

// The app's executable also runs its helper processes (as on macOS): the card check, which may
// hang in the card's driver and is then stopped with its process group, and the PIN dialog.
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == CardMonitor.checkArgument, let module = arguments.dropFirst().first {
    setpgid(0, 0)
    print(PKCS11Probe.probe(module: module).encoded)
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
// One instance: starting the app again brings its window forward.
let application = adw_application_new(LinuxPaths.applicationID, G_APPLICATION_DEFAULT_FLAGS)
g_signal_connect_data(
    application, "activate", unsafeBitCast(activate, to: GCallback.self), nil, nil, GConnectFlags(rawValue: 0))
exit(g_application_run(cast(application), CommandLine.argc, CommandLine.unsafeArgv))
