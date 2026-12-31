public import Foundation

/// The controls in the title bar of the remote desktop window (patched FreeRDP, 0023): the desktop
/// scale of the remote computer (smaller, larger, a list) and a button that shows Distanto's
/// connection log. The client shows them only with these texts, in the user's language. On Linux
/// the title bar has no room for them: the connection bar at the top of the window (0030) shows
/// them with the buttons for full screen, minimize and disconnect (`bar`).
public struct TitleBarControls: Equatable, Sendable {
    /// Help text of the scale control.
    public var scale: String
    public var smaller: String
    public var larger: String
    /// The list's item that returns to the scale the connection started with.
    public var connectionScale: String
    /// Help text of the log button.
    public var log: String
    /// Help text of the button that shows Distanto's window (patch 0037).
    public var app: String
    /// Added to the name of a desktop whose connection is being restored (its button's help text).
    public var reconnecting: String
    /// The labels of the connection bar (Linux); `nil`: no bar.
    public var bar: Bar?

    /// The connection bar's labels (patch 0030).
    public struct Bar: Equatable, Sendable {
        public var log: String
        /// Leaves full screen.
        public var window: String
        public var fullScreen: String
        public var disconnect: String
        /// A percentage, `%u` the number ("150 %", "150%").
        public var percent: String

        public init(log: String, window: String, fullScreen: String, disconnect: String, percent: String = "%u%") {
            self.log = log
            self.window = window
            self.fullScreen = fullScreen
            self.disconnect = disconnect
            self.percent = percent
        }

        /// The percentage as the connection settings write it (`ProfileEditor.percent`), `%u` the number.
        public static func percentFormat(locale: Locale) -> String {
            let sample = ProfileEditor.percent(100, locale: locale)
            return sample.contains("100") ? sample.replacingOccurrences(of: "100", with: "%u") : "%u%"
        }
    }

    public init(
        scale: String, smaller: String, larger: String, connectionScale: String, log: String, app: String,
        reconnecting: String, bar: Bar? = nil
    ) {
        self.scale = scale
        self.smaller = smaller
        self.larger = larger
        self.connectionScale = connectionScale
        self.log = log
        self.app = app
        self.reconnecting = reconnecting
        self.bar = bar
    }

    /// Environment variables the client reads; `name`: the connection's (in the bar).
    func environment(name: String) -> [String: String] {
        var variables = [
            "FREERDP_TITLEBAR_SCALE": scale,
            "FREERDP_TITLEBAR_SMALLER": smaller,
            "FREERDP_TITLEBAR_LARGER": larger,
            "FREERDP_TITLEBAR_DEFAULT_SCALE": connectionScale,
            "FREERDP_TITLEBAR_LOG": log,
            // With it the client also reads the list of desktops from its input (`DesktopSwitcher`).
            "FREERDP_TITLEBAR_APP": app,
            "FREERDP_TITLEBAR_RECONNECTING": reconnecting,
            // The same scales as the connection settings offer (one list for both).
            "FREERDP_TITLEBAR_SCALES": DisplaySettings.scalePresets.map(String.init).joined(separator: ","),
        ]
        if let bar {
            variables["FREERDP_TITLEBAR_NAME"] = name
            variables["FREERDP_TITLEBAR_LOG_SHORT"] = bar.log
            variables["FREERDP_TITLEBAR_APP_SHORT"] = "Distanto"
            variables["FREERDP_TITLEBAR_WINDOW"] = bar.window
            variables["FREERDP_TITLEBAR_FULLSCREEN"] = bar.fullScreen
            variables["FREERDP_TITLEBAR_DISCONNECT"] = bar.disconnect
            variables["FREERDP_TITLEBAR_PERCENT"] = bar.percent
        }
        return variables
    }

    /// The client's line when the log button is clicked: Distanto shows its log window.
    static let showLogRequest = "the user asked to show the connection log"
    /// The client's line when the user changed the scale (title bar, connection bar or shortcut):
    /// a number, or each display's own.
    static let scaleChange = "desktop scale changed by the user"
    /// What follows `scaleChange` instead of a number: each display has its own scale again.
    static let displayScale = "the scale of each display"

    /// Only the client's own line (its function and the whole text), not the text quoted elsewhere.
    public static func asksForLog(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("[sdl_run]: " + showLogRequest)
    }

    /// Texts of the client log Distanto depends on (checked against the client binary).
    public static let logMarkers = [showLogRequest, scaleChange, displayScale]
}
