internal import CAdw
import Foundation

/// What the app adds to the desktop's look so it matches the macOS app: its own symbolic icons
/// (`Resources/icons`, which GTK colours like the theme's; there are also copies of the system icons it
/// uses, for themes without them – the desktop's own are found first) and a few styles (the welcome's step
/// marks, the card's badge). Installed once the display is open, in the app and in the PIN dialog.
@MainActor
enum AppStyle {
    private static var installed = false

    static func install() {
        guard !installed, let display = gdk_display_get_default() else { return }
        installed = true
        let provider = gtk_css_provider_new()
        gtk_css_provider_load_from_string(provider, css)
        gtk_style_context_add_provider_for_display(
            display, cast(provider), UInt32(GTK_STYLE_PROVIDER_PRIORITY_APPLICATION))
        g_object_unref(UnsafeMutableRawPointer(provider))
        let theme = gtk_icon_theme_get_for_display(display)
        if let icons = iconLocations.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            gtk_icon_theme_add_search_path(theme, icons.path(percentEncoded: false))
        }
    }

    /// Installed next to the app (`share/distanto/icons`, `scripts/stage-linux.sh`), else (debug
    /// builds in the repository) the sources. The icons are in the fallback theme's folders
    /// (`hicolor/scalable/actions`, which the system's `index.theme` lists): GTK colours only icons
    /// of a theme, not loose files on the search path.
    static var iconLocations: [URL] {
        let executable = URL(filePath: "/proc/self/exe").resolvingSymlinksInPath()
        var locations = [executable.deletingLastPathComponent().appending(path: "../share/distanto/icons").standardized]
        #if DEBUG
            locations.append(
                URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/icons")
                    .standardized)
        #endif
        return locations
    }

    /// The step marks as the macOS app's: a number or a symbol in a tinted circle; the card's badge:
    /// a symbol in a filled circle. The tones are libadwaita's (`StatusTone.styleClass`).
    private static let css = """
        .step-mark { min-width: 24px; min-height: 24px; border-radius: 12px; font-size: 0.85em; font-weight: 800; }
        .step-mark.accent { color: @accent_color; background-color: alpha(@accent_color, 0.14); }
        .step-mark.success { color: @success_color; background-color: alpha(@success_color, 0.14); }
        .step-mark.warning { color: @warning_color; background-color: alpha(@warning_color, 0.14); }
        .step-mark.error { color: @error_color; background-color: alpha(@error_color, 0.14); }
        .status-badge { min-width: 18px; min-height: 18px; border-radius: 9px; }
        .status-badge.success { color: @success_fg_color; background-color: @success_bg_color; }
        .status-badge.warning { color: @warning_fg_color; background-color: @warning_bg_color; }
        .status-badge.error { color: @error_fg_color; background-color: @error_bg_color; }
        .welcome-subtitle { font-size: 1.15em; }
        .illustration { color: @accent_bg_color; }
        .key-combination { font-family: monospace; font-weight: 500; padding: 3px 8px; border-radius: 6px;
            background-color: alpha(currentColor, 0.1); }
        """
}
