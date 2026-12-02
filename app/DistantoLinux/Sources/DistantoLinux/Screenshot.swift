#if DEBUG
    internal import CAdw
    import DistantoKit
    import Foundation

    /// Debug builds only, for screenshots without a visible desktop (a headless session; see
    /// `scripts/linux-screenshot.sh`): `DISTANTO_SCREENSHOT=<file.png>` saves the window once it
    /// is drawn and quits; with `DISTANTO_SCREENSHOT_EDITOR=1` the selected connection's editor
    /// (or a new one) is open, with `DISTANTO_SCREENSHOT_SHORTCUTS=1` the keyboard shortcuts,
    /// `DISTANTO_SCREENSHOT_SETTINGS=1` the settings, `DISTANTO_SCREENSHOT_ABOUT=1` About;
    /// `DISTANTO_SCREENSHOT_DELAY=<seconds>` waits longer (e.g. until the
    /// card is read). The PIN dialog (its own process, started with the app's environment) has its
    /// own variable: `DISTANTO_PIN_SCREENSHOT`, and so has the log window (`DISTANTO_LOG_SCREENSHOT`,
    /// which opens it; instead of the main window's).
    @MainActor
    enum Screenshot {
        /// - Parameters:
        ///   - model: the main window's (the PIN dialog has none).
        ///   - variable: the variable with the file to save the window in.
        static func scheduleIfAsked(of window: Widget?, model: AppModel?, variable: String = "DISTANTO_SCREENSHOT") {
            let environment = ProcessInfo.processInfo.environment
            guard let path = environment[variable], let window else { return }
            if environment["DISTANTO_SCREENSHOT_EDITOR"] != nil, let model {
                if let profile = model.selectedProfile { model.beginEditing(profile) } else { model.beginNewProfile() }
            }
            // At most 25 s: the script stops the app after 30.
            let asked =
                environment["DISTANTO_SCREENSHOT_DELAY"].flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil } ?? 2
            let delay = min(max(asked, 0), 25)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))  // drawn and laid out
                let width = gtk_widget_get_width(window)
                let height = gtk_widget_get_height(window)
                let snapshot = gtk_snapshot_new()
                gdk_paintable_snapshot(gtk_widget_paintable_new(window), cast(snapshot), Double(width), Double(height))
                let node = gtk_snapshot_free_to_node(snapshot)
                let renderer = gtk_native_get_renderer(OpaquePointer(window))
                let texture = gsk_renderer_render_texture(renderer, node, nil)
                let saved = gdk_texture_save_to_png(texture, path) != 0
                FileHandle.standardError.write(Data("screenshot \(width)×\(height): \(saved ? path : "failed")\n".utf8))
                g_application_quit(g_application_get_default())
            }
        }
    }
#endif
