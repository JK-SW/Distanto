extension ClientShortcut {
    public var action: LocalizedText {
        switch self {
        case .nextDesktop: "Go to the next remote desktop"
        case .showDistanto: "Show the Distanto window"
        case .toggleFullScreen: "Switch between window and full screen"
        case .disconnect: "Disconnect"
        case .minimize: "Minimize the window"
        case .grabInput: "Capture keyboard and mouse (system shortcuts go to Windows)"
        case .toggleResizing: "Allow or prevent resizing the window"
        case .largerScale: "Increase the scale of the remote desktop"
        case .smallerScale: "Decrease the scale of the remote desktop"
        case .connectionScale: "Back to the scale set for the connection"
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
