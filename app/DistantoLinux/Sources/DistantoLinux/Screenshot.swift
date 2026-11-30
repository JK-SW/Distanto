#if DEBUG
    internal import CAdw
    import DistantoKit
    import Foundation

    /// Debug builds only, for screenshots without a visible desktop (a headless session; see
    /// `scripts/linux-screenshot.sh`): `DISTANTO_SCREENSHOT=<file.png>` saves the window once it
    /// is drawn and quits; with `DISTANTO_SCREENSHOT_EDITOR=1` the selected connection's editor
    /// (or a new one) is open.
    @MainActor
    enum Screenshot {
        static func scheduleIfAsked(of window: Widget?, model: AppModel) {
            let environment = ProcessInfo.processInfo.environment
            guard let path = environment["DISTANTO_SCREENSHOT"], let window else { return }
            if environment["DISTANTO_SCREENSHOT_EDITOR"] != nil {
                if let profile = model.selectedProfile { model.beginEditing(profile) } else { model.beginNewProfile() }
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))  // drawn and laid out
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
