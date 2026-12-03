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
        let instance = UnsafeMutableRawPointer(display).assumingMemoryBound(to: GTypeInstance.self)
        let x11 = g_type_name_from_instance(instance).map { String(cString: $0) } == "GdkX11Display"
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
