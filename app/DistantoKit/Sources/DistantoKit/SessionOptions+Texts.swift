public import Foundation

/// Texts the client shows (it gets them already translated, see `FreeRDPClientConfig`).
extension DisconnectQuestion {
    /// What the remote desktop window asks when it is closed (the settings can turn it off).
    /// `translate`: into the app's language.
    public init(translate: (LocalizedText) -> String) {
        self.init(
            title: translate(Self.title), detail: translate(Self.detail),
            disconnect: translate(SessionButton.disconnect.title), cancel: translate(Self.cancel))
    }

    static let title: LocalizedText = "Disconnect from the remote desktop?"
    #if os(macOS)
        static let detail: LocalizedText = "You can turn off this question in Distanto → Settings."
    #else
        static let detail: LocalizedText = "You can turn off this question in the Distanto settings."
    #endif
    static let cancel: LocalizedText = "Cancel"
}

extension TitleBarControls {
    /// The controls in the remote desktop window's title bar. `translate`: into the app's language;
    /// `locale`: its percentages (as the connection settings write them).
    public init(locale: Locale = .current, translate: (LocalizedText) -> String) {
        #if os(macOS)
            let bar: Bar? = nil  // the title bar has the controls
        #else
            let bar = Bar(
                log: translate(Self.logShort), window: translate(Self.exitFullScreen),
                fullScreen: translate(DisplaySettings.Mode.fullScreen.title),
                disconnect: translate(SessionButton.disconnect.title), percent: Bar.percentFormat(locale: locale))
        #endif
        self.init(
            scale: translate(Self.scaleHelp), smaller: translate(Self.smaller), larger: translate(Self.larger),
            connectionScale: translate(Self.connectionScale), log: translate(LogWindow.title),
            app: translate(WindowCommand.showDistanto),
            reconnecting: translate(ConnectionRowStatus.reconnecting.title), bar: bar)
    }

    /// The connection bar's (Linux) short label of the log button.
    static let logShort: LocalizedText = "Log"
    /// The connection bar's button that leaves full screen.
    static let exitFullScreen: LocalizedText = "Exit Full Screen"

    static let scaleHelp: LocalizedText = "Scale of the remote desktop"
    static let smaller: LocalizedText = "Smaller"
    static let larger: LocalizedText = "Larger"
    static let connectionScale: LocalizedText = "Scale When Connected"
}

extension SessionOptions {
    /// Why the computer is kept awake (shown by the system, for example in the battery settings).
    public static let preventSleepReason: LocalizedText = "Remote desktop connection (Distanto)"
}
