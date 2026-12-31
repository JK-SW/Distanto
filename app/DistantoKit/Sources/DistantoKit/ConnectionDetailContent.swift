public import Foundation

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
    /// Its remote desktop has a window ("Show Desktop").
    public var hasDesktop: Bool
    /// The attempt waits for the card, which another remote desktop or program holds.
    public var cardInUse: Bool
    /// The running connection to the same computer (its name), which keeps this one from connecting.
    public var sameComputer: String?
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
    ///   - waitingFor: the connection (its name) this one waits for.
    ///   - cardInUse, sameComputer: see the properties.
    ///   - gateway: the gateway check to show (`GatewayReachability.shown`).
    public init(
        profile: ConnectionProfile, phase: SessionPhase?, running: Bool, stopping: Bool, isLastAttempt: Bool,
        gateway: GatewayReachability?, readiness: CardReadiness, donationOffer: Bool, newVersion: String? = nil,
        waitingFor: String? = nil, cardInUse: Bool = false, sameComputer: String? = nil
    ) {
        let phase = running || isLastAttempt ? phase : nil
        showsOverview = phase?.connectionStep == nil || waitingFor != nil
        hasDesktop = running && phase?.hasDesktop == true
        self.cardInUse = running && !stopping && phase?.connectionStep != nil && waitingFor == nil && cardInUse
        self.sameComputer = running ? nil : sameComputer
        missingGateway = profile.gateway == nil
        gatewayUnreachable = !running && gateway == .unreachable
        card = !running && readiness.needsNotice ? readiness : nil
        // "No certificate found" says the same as the card's own notice, which is about now.
        let told = phase == .ended(.failed(.noCertificate)) && card != nil && readiness.certificate == nil
        session =
            if let waitingFor {
                .waiting(for: waitingFor)
            } else {
                told ? nil : SessionStatus(phase: phase, stopping: running && stopping)
            }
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
            donationOffer: showsDonationOffer, newVersion: newVersion,
            waitingFor: self.session(of: profile.id).flatMap(queuedBehind),
            cardInUse: session.isCardInUse, sameComputer: sameComputer(as: profile)?.profile?.name)
    }

    /// The main button of the selected connection's page; a connection that waits can be cancelled.
    public var sessionButton: SessionButton {
        session(of: selectedProfile?.id).flatMap(queuedBehind) != nil
            ? .cancel : SessionButton(phase: session.phase, running: session.isRunning)
    }

    /// Cancel or Disconnect on the selected connection's page.
    public func stopSelected() {
        session(of: selectedProfile?.id)?.stop()
    }

    /// The remote desktop the selected connection's page can show: its own, or that of the
    /// connection to the same computer.
    public var selectedDesktop: UUID? {
        guard let profile = selectedProfile else { return nil }
        let session = session(of: profile.id)?.isActive == true ? session(of: profile.id) : sameComputer(as: profile)
        return session?.hasDesktop == true ? session?.id : nil
    }
}
