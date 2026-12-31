import Foundation

/// The parts of the saved log's diagnostic information (`DiagnosticReport`) that do not depend on
/// the platform: the card's software, the connection, the settings and the last connection. Each
/// app adds its own (the app, the system, displays, network) and the details only it can read.
extension AppModel {
    /// Hides the computer, the gateway and the connection's name of the last connection (the log
    /// shown is its log), else of the selected one.
    public var logAnonymizer: LogAnonymizer {
        let profile = lastAttempt?.profile ?? selectedProfile
        return LogAnonymizer(
            computer: profile?.computer.host ?? "", gateway: profile?.gateway?.host, name: profile?.name ?? "")
    }

    nonisolated public static var cardSectionTitle: String { "Smart card" }

    /// - Parameters:
    ///   - readers: the readers the system lists.
    ///   - signature: describes the module's signature (the result of the check before loading).
    ///   - key: the type and size of a certificate's key ("RSA 2048"), if the platform can read it.
    public func cardSection(
        readers: String, signature: (_ path: String, _ checked: ModuleSignature?) -> String,
        key: (CardCertificate) -> String?
    ) -> DiagnosticReport.Section {
        var items: [(String, String)] = [
            ("Readers", readers),
            ("Reader with the card", cards.tokenReader ?? "-"),
            ("Card check", cards.pkcs11State.map(Self.describe) ?? "not checked"),
        ]
        if let middleware {
            items.append(("PKCS#11 module", DiagnosticReport.anonymizedPath(middleware.modulePath)))
            items.append(
                (
                    "Module signature",
                    signature(middleware.modulePath, checkedSignature(ofModuleAt: middleware.modulePath))
                ))
        } else {
            items.append(("PKCS#11 module", "not found"))
        }
        if let info = cards.moduleInfo {
            items.append(("Module", info.module.isEmpty ? "?" : info.module))
            if !info.token.isEmpty { items.append(("Card", info.token)) }
        }
        let certificates = cards.certificates
        items.append(("Certificates", "\(certificates.count) (\(certificates.filter(\.isLogon).count) for sign-in)"))
        if let certificate = signInCertificate {
            items.append(("Sign-in certificate", Self.describe(certificate, key: key(certificate))))
        }
        return .init(Self.cardSectionTitle, items)
    }

    public func connectionSection() -> DiagnosticReport.Section {
        // The one of the last connection (its result is below), else the selected one.
        guard let profile = lastAttempt?.profile ?? selectedProfile else {
            return .init("Connection", [("Connection", "none")])
        }
        let display = profile.display
        var items: [(String, String)] = [
            ("Security", profile.security.rawValue),
            ("Remembered security", securityMemory.remembered(for: profile)?.method.rawValue ?? "-"),
            ("NLA failed recently", DiagnosticReport.yesNo(securityMemory.nlaRecentlyFailed(for: profile, at: .now))),
            ("Windows sign-in", profile.windowsSignIn.rawValue),
            ("Display", display.mode.rawValue),
            ("Window size", display.windowSize?.description ?? "-"),
            ("Scale", display.validScale.map { "\($0) %" } ?? "-"),
            ("Display chosen for full screen", DiagnosticReport.yesNo(display.fullScreenDisplay != nil)),
            ("Clipboard", DiagnosticReport.yesNo(profile.redirection.clipboard)),
            ("Sound", DiagnosticReport.yesNo(profile.redirection.audio)),
            ("Certificate chosen", DiagnosticReport.yesNo(profile.certificateSHA1 != nil)),
            ("Own PKCS#11 module", DiagnosticReport.yesNo(profile.pkcs11Module != nil)),
        ]
        if profile.keepSessionActive { items.append(("Keep session active", "yes")) }
        return .init("Connection", items)
    }

    public func settingsSection() -> DiagnosticReport.Section {
        let options = SessionOptions(defaults: defaults, question: platform.disconnectQuestion())
        return .init(
            "Settings",
            [
                ("Keep the connection", DiagnosticReport.yesNo(options.keepConnection)),
                ("Prevent sleep", DiagnosticReport.yesNo(options.preventSleep)),
                ("Confirm disconnect", DiagnosticReport.yesNo(options.disconnectQuestion != nil)),
            ])
    }

    public func lastConnectionSection() -> DiagnosticReport.Section {
        let result: String =
            switch session.phase {
            case nil: "none"
            case .ended(.closedByUser): "disconnected"
            case .ended(.failed(let failure)): "failed: \(failure)"
            case let phase?: "\(phase)"
            }
        return .init(
            "Last connection",
            [
                ("Result", result),
                ("Negotiated security", session.negotiatedSecurity?.rawValue ?? "-"),
                ("Gateway", gatewayStatus.map { "\($0)" } ?? "not checked"),
            ])
    }

    nonisolated static func describe(_ state: PKCS11CardState) -> String {
        switch state {
        case .ready: "card ready"
        case .noToken: "no card"
        case .moduleNotLoadable: "module cannot be loaded"
        case .failed(let code): "failed (\(code))"
        }
    }

    /// Key type and size, sign-in use and validity; never the holder or the fingerprint.
    nonisolated static func describe(_ certificate: CardCertificate, key: String?, now: Date = .now) -> String {
        var parts: [String] = key.map { [$0] } ?? []
        parts.append(certificate.isLogon ? "smart card logon" : "no smart card logon use")
        if let notAfter = certificate.notAfter {
            let day = notAfter.formatted(.iso8601.year().month().day())
            parts.append(notAfter < now ? "expired \(day)" : "valid until \(day)")
        }
        return parts.joined(separator: ", ")
    }

    /// The result of the check before loading the module, in words.
    nonisolated public static func signatureKind(_ checked: ModuleSignature?) -> String {
        switch checked {
        case .developerID: "Developer ID"
        case .installedBySystem: "installed by the system"
        case .unverified: "signed, not by a verified developer"
        case .unsigned: "unsigned"
        case .invalid: "invalid signature"
        case nil: "not checked"
        }
    }
}
