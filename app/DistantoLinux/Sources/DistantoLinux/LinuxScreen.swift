internal import CAdw
import DistantoKit

extension ScreenMetrics {
    /// The smallest connected display, for the size of a new session window: the client opens it
    /// on the primary display (SDL on X11) or where the compositor chooses (Wayland), which GTK 4
    /// does not tell, so the window fits on any of them. GTK gives no work area (without the panel),
    /// only the whole display; the automatic size (`defaultWindowPercent`) leaves room for the panel
    /// and the title bar. In a Wayland session scale 1: the client takes the window size in the
    /// desktop's own units (X11 pixels through XWayland, Wayland points), which are GTK's points. In
    /// an X11 session (Ubuntu on Xorg) the client takes device pixels: the display's scale.
    @MainActor static func linux() -> ScreenMetrics? {
        guard let display = gdk_display_get_default(), let monitors = gdk_display_get_monitors(display) else {
            return nil
        }
        let x11 = isX11(display)
        var smallest: WindowSize?
        var scale = 1
        for index in 0..<g_list_model_get_n_items(monitors) {
            guard let monitor = g_list_model_get_item(monitors, index) else { continue }
            var geometry = GdkRectangle()
            gdk_monitor_get_geometry(OpaquePointer(monitor), &geometry)
            let factor = Int(gdk_monitor_get_scale_factor(OpaquePointer(monitor)))
            g_object_unref(monitor)
            let size = WindowSize(width: Int(geometry.width), height: Int(geometry.height))
            guard size.width > 0, size.height > 0 else { continue }
            if smallest.map({ size.width * size.height < $0.width * $0.height }) ?? true {
                smallest = size
                scale = x11 ? max(factor, 1) : 1
            }
        }
        return smallest.map { ScreenMetrics(visibleSize: $0, scale: Double(scale)) }
    }
}

/// An X11 session (Ubuntu on Xorg): the client counts device pixels there.
@MainActor
private func isX11(_ display: OpaquePointer) -> Bool {
    let instance = UnsafeMutableRawPointer(display).assumingMemoryBound(to: GTypeInstance.self)
    return g_type_name_from_instance(instance).map { String(cString: $0) } == "GdkX11Display"
}

extension ConnectedDisplay {
    /// The connected displays as GTK lists them (`linux(_:)`; GTK tells no primary display). Their
    /// position in the client's units: GTK's points, in an X11 session device pixels.
    @MainActor static var linuxCurrent: [ConnectedDisplay] {
        guard let display = gdk_display_get_default(), let monitors = gdk_display_get_monitors(display) else {
            return []
        }
        let x11 = isX11(display)
        func text(_ value: UnsafePointer<CChar>?) -> String? { value.map { String(cString: $0) } }
        var found: [LinuxMonitor] = []
        for index in 0..<g_list_model_get_n_items(monitors) {
            guard let item = g_list_model_get_item(monitors, index) else { continue }
            let monitor = OpaquePointer(item)
            var geometry = GdkRectangle()
            gdk_monitor_get_geometry(monitor, &geometry)
            let scale = x11 ? max(Int(gdk_monitor_get_scale_factor(monitor)), 1) : 1
            // Also without a connector: the client then finds it by its position.
            found.append(
                LinuxMonitor(
                    connector: text(gdk_monitor_get_connector(monitor)) ?? "",
                    manufacturer: text(gdk_monitor_get_manufacturer(monitor)),
                    model: text(gdk_monitor_get_model(monitor)),
                    description: text(gdk_monitor_get_description(monitor)),
                    x: Int(geometry.x) * scale, y: Int(geometry.y) * scale))
            g_object_unref(item)
        }
        return linux(found)
    }

    /// Calls `action` whenever a display is connected or disconnected; the returned value stops it
    /// (`stopFollowingDisplays`).
    @MainActor static func followDisplays(_ action: @escaping @MainActor () -> Void) -> gulong {
        guard let display = gdk_display_get_default(), let monitors = gdk_display_get_monitors(display) else {
            return 0
        }
        return onItemsChanged(monitors, action)
    }

    @MainActor static func stopFollowingDisplays(_ handler: gulong) {
        guard handler != 0, let display = gdk_display_get_default(), let monitors = gdk_display_get_monitors(display)
        else { return }
        g_signal_handler_disconnect(UnsafeMutableRawPointer(monitors), handler)
    }
}
