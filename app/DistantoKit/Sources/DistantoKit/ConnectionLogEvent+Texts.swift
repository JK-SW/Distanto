public import Foundation

extension ConnectionLogEvent {
    /// The sentence of the important messages view; `nil` for a line of the client (`unknown`).
    /// `locale`: of the language the texts are shown in (the scale's percentage).
    public func message(locale: Locale) -> LocalizedText? {
        LogMessage(event: self, locale: locale).text
    }
}

/// The sentences of the log (a property: the long switch is one decision, not many).
/// A new event: add it to `AppCatalogTests.logEvents` too (checks the arguments of its sentence).
private struct LogMessage {
    let event: ConnectionLogEvent
    let locale: Locale

    var text: LocalizedText? {
        switch event {
        case .connecting: "Connecting…"
        case .signingInToGateway: "Signing in to the gateway with the card…"
        case .gatewayAccepted: "The gateway accepted the card."
        case .security(.nla): "The connection to the computer is secured with NLA."
        case .security(.tls): "The connection to the computer is secured with TLS."
        case .security(.rdp):
            """
            The computer uses RDP Security with the older RC4 encryption. Windows asks for your sign-in \
            details again.
            """
        case .desktopShown: "The remote desktop is open."
        case .signedIn: "Signed in to Windows."
        case .changedCertificateTrusted:
            "The computer's changed certificate was trusted (confirmed by its fingerprint)."
        case .renewedCertificateVerified:
            "The computer's renewed certificate was verified by Kerberos and saved."
        case .connectionInterrupted: SessionStatus.reconnectingTitle
        case .gatewaySessionExpired:
            "The gateway ended the connection when its time limit ran out. Reconnecting…"
        case .soundFailed: "Playing sound failed."
        case .connectedWithoutSound:
            "Sound is off for this connection: no sound output could be opened (is a sound server running?)"
        case .reconnecting(let attempt, let total): "Reconnecting (attempt \(attempt) of \(total))…"
        case .reconnected: "The connection was restored."
        case .reconnectFailed(let failure):
            "A reconnection attempt failed: \(failure.title)"
        case .cardInUse: "Another connection or program is using the card. Waiting…"
        case .cardRemoved: "The card was removed from the reader."
        case .cardInserted: "The card is back in the reader."
        case .scaleChanged(let percent?):
            "The scale of the remote desktop was changed to \(ProfileEditor.percent(percent, locale: locale))."
        case .scaleChanged(nil): "The remote desktop uses the scale of each display again."
        case .ended(.closedByUser): "Disconnected."
        case .ended(.failed(.other(let code))): "The connection failed (\(code))"
        case .ended(.failed(let failure)): failure.title
        case .unknown: nil
        }
    }
}

extension ConnectionLogEvent.Severity {
    public var label: LocalizedText {
        switch self {
        case .info: "Information"
        case .warning: "Warning"
        case .error: "Error"
        }
    }
}

/// The connection log window.
public enum LogWindow {
    public static let title: LocalizedText = "Connection Log"
    public static let noConnection: LocalizedText = "No connection yet"
    public static let noConnectionDetail: LocalizedText = "The log of the last connection appears here."
    public static let nothingWritten: LocalizedText = "The client has not written anything yet"
    public static let nothingWrittenDetail: LocalizedText = "Its lines appear here once it starts."
    public static let show: LocalizedText = "Show"
    public static let important: LocalizedText = "Important"
    public static let details: LocalizedText = "Details"
    public static let showHelp: LocalizedText =
        "Important: the steps and problems of the connection in words. Details: every line of the log."
    public static let copy: LocalizedText = "Copy Log"
    public static let copyHelp: LocalizedText =
        "Copy what the window shows: the important messages, or every line of the log"
    public static let save: LocalizedText = "Save Log…"
    public static let saveHelp: LocalizedText = """
        Save a ZIP archive with the important messages, the whole log and diagnostic information, \
        without the names of the computer, the gateway and your account, to send it to your IT department
        """
}

extension LogWindow.Page {
    /// The title and the explanation of an empty page.
    public var emptyText: (title: LocalizedText, detail: LocalizedText)? {
        switch self {
        case .noConnection: (LogWindow.noConnection, LogWindow.noConnectionDetail)
        case .nothingWritten: (LogWindow.nothingWritten, LogWindow.nothingWrittenDetail)
        case .events, .details: nil
        }
    }
}
