import Foundation

/// What the selected connection's page shows between its name and its button, in this order: its
/// overview, then the notices – a connection without a gateway, the session, the gateway not
/// answering, the card, a newer version (Linux), the offer to support the author. Both apps only draw it.
public struct ConnectionDetailContent: Equatable, Sendable {
    /// The connection's overview; not while connecting (the steps take its place).
    public var showsOverview: Bool
    /// Saved by an older version without a gateway (`ConnectionNotice.missingGateway`).
    public var missingGateway: Bool
    /// The session of this connection only: another connection's failure is not shown here.
    public var session: SessionStatus?
    /// The following only while no connection runs: the gateway did not answer the check,
    public var gatewayUnreachable: Bool
    /// the card's notice (its module's problem or what keeps it from being used),
    public var card: CardReadiness?
    /// a newer released version (Linux, `NewVersionCheck`),
    public var newVersion: String?
    /// the one-time offer to support the author.
    public var donationOffer: Bool

    /// - Parameters:
    ///   - isLastAttempt: the session's last attempt was this connection (`AppModel.lastAttempt`).
    ///   - gateway: the gateway check to show (`GatewayReachability.shown`).
    public init(
        profile: ConnectionProfile, phase: SessionPhase?, running: Bool, stopping: Bool, isLastAttempt: Bool,
        gateway: GatewayReachability?, readiness: CardReadiness, donationOffer: Bool, newVersion: String? = nil
    ) {
        // A running session is always the selected connection's (the selection is locked).
        let phase = running || isLastAttempt ? phase : nil
        showsOverview = phase?.connectionStep == nil
        missingGateway = profile.gateway == nil
        gatewayUnreachable = !running && gateway == .unreachable
        card = !running && readiness.needsNotice ? readiness : nil
        // "No certificate found" says the same as the card's own notice, which is about now.
        let told = phase == .ended(.failed(.noCertificate)) && card != nil && readiness.certificate == nil
        session = told ? nil : SessionStatus(phase: phase, stopping: running && stopping)
        self.newVersion = running ? nil : newVersion
        self.donationOffer = !running && donationOffer
    }
}

extension AppModel {
    /// What the selected connection's page shows (`nil` without one).
    public var connectionDetail: ConnectionDetailContent? {
        guard let profile = selectedProfile else { return nil }
        return ConnectionDetailContent(
            profile: profile, phase: session.phase, running: session.isRunning, stopping: session.isStopping,
            isLastAttempt: lastAttemptIsSelected, gateway: shownGatewayStatus, readiness: cardReadiness,
            donationOffer: showsDonationOffer, newVersion: newVersion)
    }
}
