import Foundation

// MARK: - Connect

extension AppModel {
    /// - Parameter confirmingCertificate: the changed computer certificate the user trusts
    ///   (`trustNewComputerCertificate`), for this attempt only.
    public func connect(confirmingCertificate: String? = nil) {
        guard let profile = selectedProfile, canConnectAgain else { return }
        refreshMiddleware()
        guard profile.gateway != nil else {
            // Saved by an older version, which allowed connecting without a gateway.
            alert = .gatewayMissing  // Connect is disabled without a gateway; a safety net
            return
        }
        guard middleware?.modulePath != nil else {
            // A module problem (e.g. the module changed and needs approval) is shown in the window.
            if moduleProblem == nil { alert = .noMiddleware }
            return
        }
        guard let clientConfig,
            FileManager.default.isExecutableFile(atPath: platform.client.path(percentEncoded: false))
        else {
            alert = .clientMissing
            return
        }
        let session = makeSession(for: profile.id)
        session.controller.clearFinished()
        let config = clientConfig.forConnection(profile.id)
        start(session, profile) { [weak self] in
            await self?.prepare(profile, config: config, confirmingCertificate: confirmingCertificate) ?? .refused
        }
    }

    /// Reads what the client is started with, after the card check.
    private func prepare(
        _ profile: ConnectionProfile, config: FreeRDPClientConfig, confirmingCertificate: String?
    ) async -> ConnectionSession.Preparation {
        // Now the cards are read through this connection's module, which may have changed while the
        // connection waited: it is loaded only if it still may be.
        refreshMiddleware()
        guard let module = evaluateModule(of: profile).module else { return .refused }
        // The card check (PKCS#11) may still run right after inserting the card or starting.
        let card = await cards.currentState()
        if card?.state == .noToken { return .noCard }
        guard let certificate = cards.signInCertificate(preferredSHA1: profile.certificateSHA1) else {
            return .noCard
        }
        let (kerberos, plan) = await connectionSecurity(for: profile, certificate: certificate)
        guard !Task.isCancelled else { return .refused }  // no alert any more
        guard let security = plan else {
            alert = .nlaUnavailable  // it could only fail, without saying why, or connect weaker
            return .refused
        }
        do {
            try config.install(for: profile, kerberos: kerberos)
        } catch {
            logger.error("Cannot write the client settings: \(public: error)")
            alert = .clientSettingsNotSaved
            return .refused
        }
        let options = SessionOptions(defaults: platform.defaults, question: platform.disconnectQuestion())
        do throws(FreeRDPCommand.BuildError) {
            var command = try FreeRDPCommand(
                executable: platform.client, profile: profile, pkcs11Module: module,
                config: config, askPass: platform.askPass(module), screen: platform.screen(),
                certificateSHA1: certificate.sha1, smartCardReader: card?.reader, options: options,
                security: security, confirmedCertificate: confirmingCertificate, displays: platform.displays(),
                titleBar: platform.titleBarControls())
            command.environment.merge(platform.clientDebugEnvironment) { _, debug in debug }
            return .ready(
                .init(command: command, profile: profile, security: security, preventSleep: options.preventSleep))
        } catch {
            logger.error("Cannot build the client command: \(public: error)")
            alert = AppAlert(error)
            return .refused
        }
    }
}
