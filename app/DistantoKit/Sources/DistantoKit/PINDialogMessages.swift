public import Foundation

/// What happens to the PIN dialog (its own process, see `AskPassCommand`); posted as distributed
/// notifications without any data so the app can show the right status.
public enum PINDialogEvent: String, CaseIterable, Sendable {
    case shown, submitted, cancelled, timedOut

    public var notification: Notification.Name {
        Notification.Name("io.github.jk-sw.distanto.pin-prompt.\(rawValue)")
    }
}

/// Addresses the messages between the app and the PIN dialog. Each connection gets a random
/// session ID in the client's environment; the dialog inherits it from the client and names it in
/// every message, so the app ignores dialogs of other clients (another Distanto copy, another
/// process) and closes only the dialog of its own connection.
public enum PINDialogMessages {
    /// Posted by the app on Cancel or Disconnect: the dialog of that session closes at once.
    public static let close = Notification.Name("io.github.jk-sw.distanto.pin-prompt.close")

    /// The environment variable with the session ID.
    public static let sessionVariable = "DISTANTO_PIN_SESSION"

    /// The connection's name and computer, shown in the dialog.
    public static let connectionVariable = "DISTANTO_PIN_CONNECTION"
    public static let computerVariable = "DISTANTO_PIN_COMPUTER"

    public static func newSessionID() -> String {
        UUID().uuidString
    }

    /// The session ID of the environment, if it holds a usable one.
    public static func sessionID(in environment: [String: String]) -> String? {
        environment[sessionVariable].flatMap { UUID(uuidString: $0)?.uuidString }
    }

    /// The name of the connection the PIN is for (several may be open), as the dialog shows it above
    /// the computer (`host`); `nil` when it would say the same.
    public static func connection(in environment: [String: String], host: String?) -> String? {
        guard let name = environment[connectionVariable], !name.isEmpty else { return nil }
        guard let host else { return name }
        let same = [host, environment[computerVariable]].contains { $0?.lowercased() == name.lowercased() }
        return same ? nil : name
    }

    /// The notification came from the dialog of `session`.
    public static func isFrom(session: String?, sender: Any?) -> Bool {
        guard let session else { return false }
        return (sender as? String) == session
    }
}
