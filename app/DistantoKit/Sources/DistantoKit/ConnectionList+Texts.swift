extension ConnectionList {
    /// The heading of the list.
    public static let title: LocalizedText = "Connections"
    /// The name a new connection starts with.
    public static let newConnectionName: LocalizedText = "My Computer"
    /// The name of the file filter when importing (Linux; macOS chooses the type, without a name).
    public static let rdpFiles: LocalizedText = "Remote Desktop Files (.rdp)"
}

/// What the user can do with the connections (sidebar, menu, welcome and connection views).
public enum ConnectionCommand: CaseIterable, Sendable {
    case newConnection
    case importRDPFile
    case editConnection

    public var title: LocalizedText {
        switch self {
        case .newConnection: "New Connection…"
        case .importRDPFile: "Import .rdp File…"
        case .editConnection: "Edit Connection"
        }
    }
}
