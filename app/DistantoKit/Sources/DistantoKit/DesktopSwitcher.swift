public import Foundation

/// The buttons in a remote desktop window that bring another desktop or Distanto forward (patch
/// 0037): what the app tells the client (`ClientControl`) and what the client asks for (its log).
public enum DesktopSwitcher {
    /// A remote desktop that has a window.
    public struct Desktop: Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var isReconnecting: Bool
        /// Its client: on macOS the client in front hands the activation over to it.
        public var processID: Int32

        public init(id: UUID, name: String, isReconnecting: Bool, processID: Int32) {
            self.id = id
            self.name = name
            self.isReconnecting = isReconnecting
            self.processID = processID
        }
    }

    /// The desktops as the client of `own` gets them; it replaces the list it had. One line each:
    /// `desktop <id> <own|other|reconnecting> <process ID> <name>`.
    static func message(_ desktops: [Desktop], own: UUID) -> String {
        var lines = ["desktops"]
        for desktop in desktops {
            let state = desktop.id == own ? "own" : desktop.isReconnecting ? "reconnecting" : "other"
            lines.append("desktop \(desktop.id.uuidString) \(state) \(desktop.processID) \(oneLine(desktop.name))")
        }
        return (lines + ["end", ""]).joined(separator: "\n")
    }

    /// The client's window comes forward. `token`: what the desktop where the user clicked got from
    /// the window system (Linux), without which it would not let another program's window forward.
    static func activation(token: String) -> String { "activate \(token)\n" }

    /// Line breaks and control characters would end the line in the protocol.
    private static func oneLine(_ name: String) -> String {
        String(
            name.map { character in
                let isControl = character.unicodeScalars.contains { $0.properties.generalCategory == .control }
                return character.isNewline || isControl ? " " : character
            })
    }

    /// What the user clicked in a remote desktop window.
    public enum Request: Equatable, Sendable {
        /// `token` as in `activation`; empty on macOS (the client brings the other one forward itself).
        case desktop(UUID, token: String)
        case mainWindow(token: String)
    }

    static let desktopRequest = "the user asked to show the desktop"
    static let mainWindowRequest = "the user asked to show the main window"

    /// Only the client's own line (its function, then the whole text), not the text quoted elsewhere.
    static func request(in line: String) -> Request? {
        guard let start = line.range(of: "[sdl_run]: the user asked to show the ") else { return nil }
        let text = line[line.index(start.lowerBound, offsetBy: "[sdl_run]: ".count)...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix(mainWindowRequest) {
            return token(in: text.dropFirst(mainWindowRequest.count)).map { .mainWindow(token: $0) }
        }
        guard text.hasPrefix(desktopRequest + " ") else { return nil }
        let rest = text.dropFirst(desktopRequest.count + 1)
        guard let id = UUID(uuidString: String(rest.prefix(36))) else { return nil }
        return token(in: rest.dropFirst(36)).map { .desktop(id, token: $0) }
    }

    /// `rest` is empty or ` (token <token>)`; `nil` for anything else.
    private static func token(in rest: Substring) -> String? {
        if rest.isEmpty { return "" }
        guard rest.hasPrefix(" (token "), rest.hasSuffix(")") else { return nil }
        let token = String(rest.dropFirst(" (token ".count).dropLast())
        // It goes on to another client or GTK: only what the window systems make.
        let allowed = token.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.:/+=".contains($0)) }
        return allowed && token.count <= 256 ? token : nil
    }

    /// Texts of the client log Distanto depends on (checked against the client binary).
    public static let logMarkers = [desktopRequest, mainWindowRequest]
}
