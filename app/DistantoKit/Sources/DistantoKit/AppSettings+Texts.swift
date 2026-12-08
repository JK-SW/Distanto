/// The app's settings (each connection has its own in the editor); stored under
/// `SessionOptions.Key`, all on until turned off.
public enum AppSettings {
    public enum Option: CaseIterable, Sendable {
        case keepConnection
        case preventSleep
        case confirmDisconnect
        case automaticUpdates

        /// The key in the user defaults; on macOS `nil` for the updates (Sparkle keeps its own), on
        /// Linux the check for a newer version (`NewVersionCheck`).
        public var defaultsKey: String? {
            switch self {
            case .keepConnection: SessionOptions.Key.keepConnection
            case .preventSleep: SessionOptions.Key.preventSleep
            case .confirmDisconnect: SessionOptions.Key.confirmDisconnect
            case .automaticUpdates:
                #if os(macOS)
                    nil
                #else
                    NewVersionCheck.enabledKey
                #endif
            }
        }

        public var title: LocalizedText {
            switch self {
            case .keepConnection: "Keep the connection alive and restore it after an outage"
            case .preventSleep: Self.preventSleepTitle
            case .confirmDisconnect: "Ask before disconnecting"
            case .automaticUpdates: "Check for updates automatically"
            }
        }

        /// Below the title. `updatesAvailable`: whether this build can update itself.
        public func explanation(updatesAvailable: Bool = true) -> LocalizedText {
            switch self {
            case .keepConnection:
                "After a short network outage Distanto tries to connect again without you having to enter the PIN."
            case .preventSleep: Self.preventSleepExplanation
            case .confirmDisconnect: Self.confirmDisconnectExplanation
            case .automaticUpdates:
                updatesAvailable
                    ? "Once a day Distanto asks GitHub whether a new version is available. Nothing about you is sent."
                    : "Updates are not available in this build."
            }
        }

        #if os(macOS)
            private static let preventSleepTitle: LocalizedText = "Keep the Mac awake while connected"
            private static let preventSleepExplanation: LocalizedText =
                "The display may still turn off; closing the lid still puts the Mac to sleep."
            private static let confirmDisconnectExplanation: LocalizedText =
                "When you close the remote desktop window or press ⌘Q in it."
        #else
            private static let preventSleepTitle: LocalizedText = "Keep the computer awake while connected"
            private static let preventSleepExplanation: LocalizedText =
                "The display may still turn off; closing the lid still puts the computer to sleep."
            private static let confirmDisconnectExplanation: LocalizedText =
                "When you close the remote desktop window."
        #endif
    }

    /// The options in the section about connecting (the updates are in their own, without a title).
    public static let connectionOptions: [Option] = [.keepConnection, .preventSleep, .confirmDisconnect]
    public static let connectionSection: LocalizedText = "Connection"
    /// The window's title (Linux; macOS names its settings window itself).
    public static let title: LocalizedText = "Settings"
    /// The item of the main menu that opens them (Linux).
    public static let open: LocalizedText = "Settings…"
    public static let connectionFooter: LocalizedText = "Changes apply to the next connection."
}
