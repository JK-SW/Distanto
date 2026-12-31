public import Foundation

// MARK: - Connection security

extension AppModel {
    /// The root CA above the card certificate for Kerberos (PKINIT), kept once found. One not found
    /// is looked up again only after the network changed or the computer required NLA (each lookup
    /// may take 10 s, e.g. where the download is reachable only on the organization's network).
    public func pkinitAnchor(for certificate: CardCertificate) async -> Data? {
        if let known = securityMemory.anchor(forCertificate: certificate.sha1) { return known }
        if pkinitLookupFailed.contains(certificate.sha1) { return nil }
        guard let der = certificate.der, let root = await platform.findRootCA(der) else {
            logger.info("No root certification authority found for the card certificate")
            pkinitLookupFailed.insert(certificate.sha1)
            return nil
        }
        securityMemory.rememberAnchor(root, forCertificate: certificate.sha1)
        return root
    }

    /// Kerberos for NLA and the security the connection is made with (`nil`: NLA needed, not possible).
    public func connectionSecurity(for profile: ConnectionProfile, certificate: CardCertificate) async
        -> (KerberosSetup, SecurityPlan?)
    {
        let now = Date()
        let remembered = securityMemory.remembered(for: profile)
        let nlaFailed = securityMemory.nlaRecentlyFailed(for: profile, at: now)
        // Not for a computer without a domain or without a gateway: NLA cannot work there anyway.
        let needsKerberos = SecurityPlan.needsKerberos(
            profile.security, remembered: remembered, nlaFailed: nlaFailed,
            nlaPossible: profile.gateway != nil && kerberosRealm(of: profile.computer) != nil, at: now)
        let kerberos = KerberosSetup(
            plugins: platform.kerberosPlugins, computer: profile.computer,
            gateway: profile.gateway, anchor: needsKerberos ? await pkinitAnchor(for: certificate) : nil)
        let state: SecurityPlan.Kerberos =
            if !needsKerberos { .notNeeded } else if kerberos.isUsable { .ready } else if kerberos.waitsForAnchor {
                .missingAnchor
            } else { .impossible }
        let security = SecurityPlan.make(
            profile.security, remembered: remembered, nlaFailed: nlaFailed, kerberos: state, at: now)
        return (kerberos, security)
    }

    /// Automatic security remembers what the computer chose (see `SecurityPlan`).
    func rememberNegotiatedSecurity(of session: ConnectionSession) {
        guard let lastAttempt = session.lastAttempt, lastAttempt.security.remembersOutcome,
            let method = session.controller.negotiatedSecurity
        else { return }
        logger.info("Connection security negotiated: \(public: method.rawValue)")
        securityMemory.remember(lastAttempt.security.remembering(method, at: Date()), for: lastAttempt.profile)
    }

    /// What is remembered after a failed connection (`SecurityPlan.outcome`); a weaker method only
    /// when the user confirms it (`connectWithWeakerSecurity`), never unnoticed.
    func securityOutcome(_ end: SessionEnd, of session: ConnectionSession) {
        guard let lastAttempt = session.lastAttempt, case .failed(let failure) = end else { return }
        // The computer requires NLA: look for the root CA again at once.
        if lastAttempt.security.requiresNLAWithoutAnchor(after: failure) { pkinitLookupFailed = [] }
        switch lastAttempt.security.outcome(of: failure) {
        case .keep:
            break
        case .letComputerChooseAgain:
            logger.info("Computer chooses the connection security again after \(public: failure)")
            securityMemory.letComputerChooseAgain(for: lastAttempt.profile)
        case .rememberNLAFailed:
            logger.info("NLA failed with automatic security: the next attempts go without it")
            securityMemory.rememberNLAFailed(for: lastAttempt.profile, at: Date())
        }
    }

    /// The selected connection's last attempt.
    public var lastAttempt: (profile: ConnectionProfile, security: SecurityPlan)? {
        session(of: selectedProfile?.id)?.lastAttempt
    }

    /// The last attempt is the selected connection, unchanged (an action on its failure is meant for it).
    var lastAttemptIsSelected: Bool {
        guard let lastAttempt, let selected = selectedProfile else { return false }
        return lastAttempt.profile.id == selected.id && lastAttempt.profile.computer == selected.computer
    }

    /// The failure of the last attempt, when it is the selected connection.
    private var selectedFailure: SessionFailure? {
        guard lastAttemptIsSelected, case .ended(.failed(let failure)) = session.phase else { return nil }
        return failure
    }

    /// Automatic security failed with NLA and connects without it next time (the failure says so).
    public var connectsWithoutNLANextTime: Bool {
        guard let lastAttempt, let failure = selectedFailure else { return false }
        return lastAttempt.security.outcome(of: failure) == .rememberNLAFailed
    }

    /// The computer requires NLA, which failed before and was not offered (`SecurityPlan.requiresWithheldNLA`).
    public var requiresFailedNLA: Bool {
        guard let lastAttempt, let failure = selectedFailure else { return false }
        return lastAttempt.security.requiresWithheldNLA(after: failure)
    }

    /// The computer was not reached with the remembered RDP security; it may require stronger now.
    public var computerMayRequireStrongerSecurity: Bool {
        guard let lastAttempt, let failure = selectedFailure else { return false }
        return lastAttempt.security.mayRequireStrongerSecurity(after: failure)
    }

    /// The computer requires NLA and the root CA of the card was not found.
    public var requiresNLAWithoutAnchor: Bool {
        guard let lastAttempt, let failure = selectedFailure else { return false }
        return lastAttempt.security.requiresNLAWithoutAnchor(after: failure)
    }

    /// What the failure's advice depends on (DistantoKit `SessionFailure.advice`).
    public var failureContext: FailureContext {
        var context = FailureContext()
        context.computerMayRequireStrongerSecurity = computerMayRequireStrongerSecurity
        context.requiresFailedNLA = requiresFailedNLA
        context.requiresNLAWithoutAnchor = requiresNLAWithoutAnchor
        context.computerRequires = session.computerRequires
        context.securityWeakened = securityWeakened
        context.connectsWithoutNLANextTime = connectsWithoutNLANextTime
        context.trustableFingerprint = canTrustNewComputerCertificate ? session.changedCertificateFingerprint : nil
        return context
    }

    /// The user wants to try NLA again.
    public func tryNLAAgain() {
        guard requiresFailedNLA, let lastAttempt else { return }
        connect()
        guard isBusy else { return }  // it did not start
        // Before the method is chosen (`prepare` runs after this).
        logger.info("NLA tried again by the user")
        securityMemory.forgetNLAFailed(for: lastAttempt.profile)
    }

    /// The computer's certificate changed and the user may trust the new one (same connection).
    public var canTrustNewComputerCertificate: Bool {
        lastAttemptIsSelected && session.phase == .ended(.failed(.computerCertificateChanged))
            && session.changedCertificateFingerprint != nil
    }

    /// The computer used to accept TLS or NLA and now offers only weaker security
    /// (`SecurityPlan.isWeakened`).
    public var securityWeakened: Bool {
        guard let lastAttempt, let failure = selectedFailure else { return false }
        return lastAttempt.security.isWeakened(by: failure)
    }

    /// The user confirmed that the computer's weaker security is intended: it is remembered (no
    /// round of methods the computer refuses), or, if the client did not say which, it chooses again.
    public func connectWithWeakerSecurity() {
        guard securityWeakened, let lastAttempt else { return }
        let offered = session.computerOffers
        connect()
        guard isBusy else { return }  // it did not start
        // Before the method is chosen (`prepare` runs after this).
        logger.info("Weaker connection security accepted by the user")
        securityMemory.forget(for: lastAttempt.profile)
        if let offered {
            securityMemory.remember(RememberedSecurity(method: offered, date: Date()), for: lastAttempt.profile)
        }
    }

    /// The user trusts the computer's new certificate (after `computerCertificateChanged`).
    public func trustNewComputerCertificate() {
        guard canTrustNewComputerCertificate, let fingerprint = session.changedCertificateFingerprint else { return }
        logger.info("New computer certificate accepted by the user")
        // Only the certificate the user was shown replaces the trusted one, not any that comes next.
        connect(confirmingCertificate: fingerprint)
    }
}

extension AppModel {
    /// The method automatic security uses now for the saved profile `id` (shown in its settings);
    /// `nil` when the computer chooses again (the remembered method stays the weakest allowed).
    public func rememberedSecurity(for id: UUID) -> SecurityMethod? {
        guard let profile = profiles.first(where: { $0.id == id }),
            let remembered = securityMemory.remembered(for: profile), remembered.isCurrent(at: Date())
        else { return nil }
        return remembered.method
    }
}
