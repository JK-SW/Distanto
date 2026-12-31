import Foundation

extension SessionPhase {
    /// The step of a connection attempt the main window shows as in progress: 0 starting the
    /// client, 1 the card's PIN, 2 signing in to the gateway, 3 connecting to the computer; `nil`
    /// outside an attempt.
    /// The client reports the gateway sign-in only after it used the PIN (FreeRDP patch 0001), so
    /// the steps never go back.
    public var connectionStep: Int? {
        switch self {
        case .starting: 0
        case .waitingForPIN: 1
        case .authenticatingGateway: 2
        case .connectingComputer: 3
        case .connected, .reconnecting, .ended: nil
        }
    }
}

extension SessionFailure {
    /// An error when the connection was stopped for safety or the card is locked; otherwise a
    /// warning (trying again or fixing the settings helps).
    public var tone: StatusTone {
        switch self {
        case .cardLocked, .untrustedCertificate, .gatewayCertificateNotPublic, .gatewayCertificateChanged,
            .computerCertificateChanged:
            .error
        default: .warning
        }
    }
}

/// What the main window shows about the session (`nil`: nothing – no attempt yet, or the user
/// closed the session).
public enum SessionStatus: Equatable, Sendable {
    /// Another connection (its name) uses the card first.
    case waiting(for: String)
    /// Cancel or Disconnect was chosen and the client is quitting.
    case stopping(hadDesktop: Bool)
    /// A connection attempt: the steps, `current` in progress (`ConnectionStep`).
    case steps(current: ConnectionStep)
    case connected
    case reconnecting
    case failed(SessionFailure)

    public init?(phase: SessionPhase?, stopping: Bool) {
        if stopping {
            self = .stopping(hadDesktop: phase?.hasDesktop == true)
            return
        }
        switch phase {
        case nil, .ended(.closedByUser)?: return nil
        case .starting?: self = .steps(current: .startClient)
        case .waitingForPIN?: self = .steps(current: .cardPIN)
        case .authenticatingGateway?: self = .steps(current: .gatewaySignIn)
        case .connectingComputer?: self = .steps(current: .connectComputer)
        case .connected?: self = .connected
        case .reconnecting?: self = .reconnecting
        case .ended(.failed(let failure))?: self = .failed(failure)
        }
    }

    public var tone: StatusTone {
        switch self {
        case .waiting, .stopping, .steps: .neutral
        case .connected: .success
        case .reconnecting: .info
        case .failed(let failure): failure.tone
        }
    }
}

/// The steps of a connection attempt, in their order.
public enum ConnectionStep: Int, CaseIterable, Comparable, Sendable {
    case startClient, cardPIN, gatewaySignIn, connectComputer

    public enum State: Sendable { case done, inProgress, waiting }

    public func state(current: ConnectionStep) -> State {
        self < current ? .done : self == current ? .inProgress : .waiting
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The main button of the selected connection.
public enum SessionButton: Sendable {
    /// Disabled until everything is ready (`AppModel.isReadyToConnect`).
    case connect
    /// An attempt runs: it is cancelled (there is no desktop to disconnect from yet).
    case cancel
    case disconnect

    public init(phase: SessionPhase?, running: Bool) {
        guard running else {
            self = .connect
            return
        }
        self = phase?.hasDesktop == true ? .disconnect : .cancel
    }
}

extension GatewayReachability {
    /// The result to show: none during a session (it would be stale) or after an attempt that
    /// failed because the gateway did not answer (the failure says so).
    public static func shown(_ result: GatewayReachability?, sessionRunning: Bool, phase: SessionPhase?)
        -> GatewayReachability?
    {
        guard !sessionRunning, phase != .ended(.failed(.gatewayUnreachable)) else { return nil }
        return result
    }
}
