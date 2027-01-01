public import Foundation
public import Observation

/// One saved connection's session: the running or last one. Several run side by side, each with its
/// own client, log and PIN dialog (`AppModel.sessions`).
@MainActor
@Observable
public final class ConnectionSession: Identifiable {
    /// The connection's (`ConnectionProfile.id`).
    nonisolated public let id: UUID
    public let controller: SessionController
    /// The connection as it was made or last made and its security, for what follows its outcome.
    public internal(set) var lastAttempt: (profile: ConnectionProfile, security: SecurityPlan)?
    /// It is this connection's turn: the card check and the rest of `AppModel.prepare` run.
    var preparing: ConnectionProfile?
    @ObservationIgnored var preparation: Task<Void, Never>?
    /// It waits for another connection to sign in (`AppModel.startNext`).
    var waiting: Waiting?
    /// It was cancelled before its client started.
    @ObservationIgnored var onCancelled: (() -> Void)?
    @ObservationIgnored var reachedDesktop = false
    /// The connection whose remote desktop works with the card while this one starts: Windows reads its
    /// certificates for a minute or more after signing in, and this client gets to the card slowly. For
    /// the user it still waits in the queue (`AppModel.queuedBehind`).
    var cardUser: UUID?

    /// An attempt before its turn. Prepared only then: the card may be another one by that time.
    struct Waiting {
        var profile: ConnectionProfile
        var prepare: @MainActor () async -> Preparation
        /// Another connection signed in first, so the user may not be looking any more.
        var hadToWait = false
    }

    enum Preparation {
        case ready(Prepared)
        /// No card, or none this connection can sign in with.
        case noCard
        /// It cannot start; the user was told why.
        case refused
    }

    /// What the client is started with.
    struct Prepared {
        var command: FreeRDPCommand
        var profile: ConnectionProfile
        var security: SecurityPlan
        var preventSleep: Bool
    }

    init(id: UUID, controller: SessionController) {
        self.id = id
        self.controller = controller
    }

    public var isPreparing: Bool { preparing != nil }
    public var isWaiting: Bool { waiting != nil }
    /// It starts, waits or runs: its settings must not change and it cannot be started again.
    public var isActive: Bool { controller.isRunning || isPreparing || isWaiting }
    /// Its turn came, but it did not get to the PIN yet.
    var isStarting: Bool { isPreparing || (controller.isRunning && controller.phase == .starting) }
    /// The remote desktop has a window.
    public var hasDesktop: Bool { controller.isRunning && controller.phase?.hasDesktop == true }
    /// It uses the card and may ask for the PIN: the next connection waits until the desktop shows.
    var isSigningIn: Bool { isPreparing || (controller.isRunning && !hasDesktop) }
    /// The connection being made, or made last.
    var profile: ConnectionProfile? { preparing ?? waiting?.profile ?? lastAttempt?.profile }

    /// Cancels the attempt (also a waiting one) or disconnects.
    public func stop() {
        guard isWaiting || isPreparing else { return controller.stop() }
        waiting = nil
        preparation?.cancel()
        preparation = nil
        preparing = nil
        cardUser = nil
        onCancelled?()
    }
}

/// What the sidebar shows about a connection next to its name; `nil`: nothing.
public enum ConnectionRowStatus: Equatable, Sendable {
    case waiting, connecting, pin, connected, reconnecting, stopping, failed

    /// - Parameter waiting: for another connection to sign in.
    public init?(phase: SessionPhase?, stopping: Bool, waiting: Bool, preparing: Bool) {
        if waiting {
            self = .waiting
        } else if preparing {
            self = .connecting
        } else if stopping {
            self = .stopping
        } else {
            switch phase {
            case nil, .ended(.closedByUser)?: return nil
            case .waitingForPIN?: self = .pin
            case .starting?, .authenticatingGateway?, .connectingComputer?: self = .connecting
            case .connected?: self = .connected
            case .reconnecting?: self = .reconnecting
            case .ended(.failed)?: self = .failed
            }
        }
    }

    public var tone: StatusTone {
        switch self {
        case .connected: .success
        case .failed: .warning
        case .reconnecting: .info
        case .waiting, .connecting, .pin, .stopping: .neutral
        }
    }

    /// The picture in the list; each one differs by its shape, not only by the color.
    public enum Mark: Equatable, Sendable {
        /// A spinner: something is in progress.
        case progress
        case clock, key, checkmark, arrows, warning
    }

    public var mark: Mark {
        switch self {
        case .connecting, .stopping: .progress
        case .waiting: .clock
        // Not a spinner: it waits for the user.
        case .pin: .key
        case .connected: .checkmark
        case .reconnecting: .arrows
        case .failed: .warning
        }
    }
}

/// Gives every session what the PIN dialogs report; the platform is asked to observe them once.
@MainActor
final class PINDialogRelay {
    private var observers: [PINDialogObserver] = []

    /// The platform for the sessions: observing goes through this relay.
    func platform(_ platform: SessionPlatform) -> SessionPlatform {
        platform.observePINDialogs { [weak self] event, session in
            self?.observers.forEach { $0(event, session) }
        }
        var relayed = platform
        relayed.observePINDialogs = { [weak self] in self?.observers.append($0) }
        return relayed
    }
}
