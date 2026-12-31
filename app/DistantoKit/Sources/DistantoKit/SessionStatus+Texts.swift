extension SessionStatus {
    public static func stoppingTitle(hadDesktop: Bool) -> LocalizedText {
        hadDesktop ? "Disconnecting…" : "Cancelling…"
    }

    public static let connectedTitle: LocalizedText = "Connected"
    public static let reconnectingTitle: LocalizedText = "The connection was interrupted. Reconnecting…"
    /// Below the title where the remote desktop is in front (the panel over it).
    public static let reconnectingDetail: LocalizedText =
        "The remote desktop does not respond until the connection is restored."

    public static let waitingTitle: LocalizedText = "Waiting in the queue"
    /// Below the title: what it waits for.
    public static func waitingDetail(for connection: String) -> LocalizedText {
        "The connection \(connection) is using the card now. This one connects by itself once the card is free."
    }

    /// The line shown for the status; `nil` for the steps and a failure (they show their own).
    public var title: LocalizedText? {
        switch self {
        case .waiting: Self.waitingTitle
        case .stopping(let hadDesktop): Self.stoppingTitle(hadDesktop: hadDesktop)
        case .connected: Self.connectedTitle
        case .reconnecting: Self.reconnectingTitle
        case .steps, .failed: nil
        }
    }
}

extension ConnectionStep {
    public var title: LocalizedText {
        switch self {
        case .startClient: "Start the client"
        case .cardPIN: "Card PIN"
        case .gatewaySignIn: "Sign in to the gateway"
        case .connectComputer: "Connect to the computer"
        }
    }

    /// Shown below the step while it is in progress.
    public var hint: LocalizedText? {
        self == .cardPIN ? "Enter the PIN of your card in the dialog." : nil
    }
}

extension ConnectionStep.State {
    /// For screen readers (the marks are pictures); nothing for a step still waiting.
    public var accessibilityValue: LocalizedText? {
        switch self {
        case .done: "Done"
        case .inProgress: "In progress"
        case .waiting: nil
        }
    }
}

extension SessionButton {
    public var title: LocalizedText {
        switch self {
        case .connect: "Connect"
        case .cancel: "Cancel"
        case .disconnect: "Disconnect"
        }
    }
}

/// Notices next to the selected connection.
public enum ConnectionNotice: Sendable {
    /// A connection saved by an older version without a gateway: Distanto connects only through one.
    case missingGateway
    /// The gateway did not answer the check while idle.
    case gatewayUnreachable
    /// Another remote desktop or program holds the card; the attempt waits.
    case cardInUse
    /// Another connection to the same computer runs (its name).
    case sameComputer(String)

    public var title: LocalizedText {
        switch self {
        case .missingGateway: "The connection has no gateway"
        case .gatewayUnreachable:
            "The gateway cannot be reached. Check your internet connection and the gateway address."
        case .cardInUse: "Another connection or program is using the card"
        case .sameComputer(let connection): "The computer is already in use by the connection \(connection)"
        }
    }

    public var message: LocalizedText? {
        switch self {
        case .missingGateway:
            "Distanto connects only through an RD Gateway, which protects the connection and your PIN."
        case .gatewayUnreachable: nil
        case .cardInUse: "Connecting continues by itself as soon as the card is free."
        case .sameComputer:
            "Windows allows you one session on a computer. Disconnect that connection first."
        }
    }

    public var tone: StatusTone {
        switch self {
        case .cardInUse, .sameComputer: .info
        case .missingGateway, .gatewayUnreachable: .warning
        }
    }
}

/// The one-time offer to support the author (`DonationPrompt`).
public enum DonationOffer {
    public static let message: LocalizedText =
        "You have been using Distanto for a while. If it helps you, you can support the author."
    public static let support: LocalizedText = "Support on Ko-fi"
    public static let close: LocalizedText = "Close and do not show again"
}

extension ConnectionRowStatus {
    /// Next to the connection in the list (and read by screen readers).
    public var title: LocalizedText {
        switch self {
        case .waiting: "Waiting"
        case .connecting: "Connecting…"
        case .pin: "Waiting for the PIN"
        case .connected: "Connected"
        case .reconnecting: "Reconnecting…"
        case .stopping: "Disconnecting…"
        case .failed: "Not connected"
        }
    }
}

/// Bringing a window forward (the selected connection's page, the Dock menu, the remote desktops' windows).
public enum WindowCommand {
    public static let showDesktop: LocalizedText = "Show Desktop"
    public static let showDistanto: LocalizedText = "Show Distanto"
    /// The Dock menu's items for one of several connections.
    public static func disconnect(_ connection: String) -> LocalizedText { "Disconnect \(connection)" }
}
