/// Commands of the app's menus and toolbar (the connection commands are `ConnectionCommand`, the
/// log window `LogWindow`).
public enum AppCommand: CaseIterable, Sendable {
    case about
    case checkForUpdates
    case userGuide
    case keyboardShortcuts
    /// Shows the list of connections again after it was hidden.
    case showConnections

    public var title: LocalizedText {
        switch self {
        case .about: "About Distanto"
        case .checkForUpdates: "Check for Updates…"
        case .userGuide: "Distanto User Guide"
        case .keyboardShortcuts: "Keyboard Shortcuts"
        case .showConnections: "Show Connections"
        }
    }
}

/// The menu of the window's header bar on Linux (settings, about).
public enum MainMenu {
    public static let title: LocalizedText = "Main Menu"
}

/// Asked when the app quits while a connection is running.
public enum QuitQuestion {
    public static let title: LocalizedText = "Quit Distanto and disconnect?"
    public static let message: LocalizedText = "The remote desktop connection will be closed."
    /// With several connections open.
    public static func message(connections: Int) -> LocalizedText {
        connections > 1 ? "\(connections) connections will be closed." : message
    }
    public static let quit: LocalizedText = "Quit and Disconnect"
    public static let cancel: LocalizedText = "Cancel"
}
