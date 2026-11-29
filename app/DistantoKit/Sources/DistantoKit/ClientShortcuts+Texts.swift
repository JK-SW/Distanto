extension ClientShortcut {
    public var action: LocalizedText {
        switch self {
        case .toggleFullScreen: "Switch between window and full screen"
        case .disconnect: "Disconnect"
        case .minimize: "Minimize the window"
        case .grabInput: "Capture keyboard and mouse (system shortcuts go to Windows)"
        case .toggleResizing: "Allow or prevent resizing the window"
        }
    }

    public static let title = AppCommand.keyboardShortcuts.title
    public static let others: LocalizedText = "All other key combinations are sent to Windows."

    #if os(macOS)
        public static let intro: LocalizedText =
            "In the remote desktop window hold the left ⌃ Control, ⌥ Option and ⇧ Shift keys and press:"
    #else
        public static let intro: LocalizedText =
            "In the remote desktop window hold the left Ctrl, Alt and Shift keys and press:"
    #endif
}
