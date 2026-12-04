internal import CAdw
import DistantoKit
import Foundation

/// Opens a web address in the user's browser (the user guide, the donation page): through
/// `GtkUriLauncher`, with the app's active window as parent, so on Wayland the browser gets the
/// window's activation token and comes to the front (the desktop portal in a sandbox). When nothing
/// opens it (no browser set up), the reason is logged.
@MainActor
enum WebLink {
    private static let logger = AppLogger.standardError(category: "app")

    static func open(_ url: URL) {
        let launcher = gtk_uri_launcher_new(url.absoluteString)
        let application: UnsafeMutablePointer<GtkApplication>? = cast(g_application_get_default())
        let parent = application.flatMap { gtk_application_get_active_window($0) }
        // The launcher is released in the callback, once it answered.
        gtk_uri_launcher_launch(launcher, parent, nil, launched, nil)
    }

    fileprivate static func failed(_ message: String) {
        logger.error("Cannot open the web page: \(public: message)")
    }
}

/// The launcher answered: the page opened, or why not.
private let launched: GAsyncReadyCallback = { source, result, _ in
    let (launcher, answer) = (Int(bitPattern: source), Int(bitPattern: result))
    MainActor.assumeIsolated {
        let launcher = OpaquePointer(bitPattern: launcher)
        defer { g_object_unref(UnsafeMutableRawPointer(launcher)) }
        var error: UnsafeMutablePointer<GError>?
        guard gtk_uri_launcher_launch_finish(launcher, OpaquePointer(bitPattern: answer), &error) == 0 else { return }
        WebLink.failed(error.flatMap { $0.pointee.message.map { String(cString: $0) } } ?? "unknown reason")
        g_clear_error(&error)
    }
}
