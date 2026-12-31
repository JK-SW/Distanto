/// Keyboard shortcuts of the remote desktop window: the client's hotkeys with the modifiers
/// Distanto sets (`FreeRDPClientConfig.SDLConfig`: left Control + left Option/Alt + left Shift).
public enum ClientShortcut: CaseIterable, Identifiable, Sendable {
    case nextDesktop
    case showDistanto
    case toggleFullScreen
    case disconnect
    case minimize
    case grabInput
    case toggleResizing
    case largerScale
    case smallerScale
    case connectionScale

    public var id: Self { self }

    /// The key pressed with the modifiers, as printed on it.
    public var key: String {
        switch self {
        // Patch 0037.
        case .nextDesktop: "N"
        case .showDistanto: "H"
        case .toggleFullScreen: Self.enter
        case .disconnect: "D"
        case .minimize: "M"
        case .grabInput: "G"
        case .toggleResizing: "R"
        // Patch 0031: also the keypad, and the keys with + or - in other layouts.
        case .largerScale: "+"
        case .smallerScale: "\u{2212}"
        case .connectionScale: "0"
        }
    }

    /// The whole combination as shown (key symbols, not translated): "⌃⌥⇧ D" on macOS,
    /// "Ctrl+Alt+Shift+D" elsewhere.
    public var combination: String { Self.modifiers + key }

    #if os(macOS)
        static let modifiers = "⌃⌥⇧ "
        static let enter = "↩"
    #else
        static let modifiers = "Ctrl+Alt+Shift+"
        /// As printed on PC keyboards.
        static let enter = "Enter"
    #endif
}
