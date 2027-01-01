// What the apps say about a failed connection: the title, what to do and the action offered. The
// texts and their translations are in the app's string catalog; both apps show these.
import Foundation  // SIGKILL

/// What the advice for a failure depends on besides the failure itself (the app's view of the last attempt).
public struct FailureContext: Equatable, Sendable {
    /// The computer was not reached with the remembered RDP security; it may require stronger now.
    public var computerMayRequireStrongerSecurity = false
    /// The computer requires NLA, which failed before and was not offered.
    public var requiresFailedNLA = false
    /// The computer requires NLA and the root CA of the card was not found.
    public var requiresNLAWithoutAnchor = false
    /// What the computer said it requires, if it did.
    public var computerRequires: SecurityMethod?
    /// The computer used to accept TLS or NLA and now offers only weaker security.
    public var securityWeakened = false
    /// Automatic security failed with NLA and connects without it next time.
    public var connectsWithoutNLANextTime = false
    /// The changed computer certificate's SHA-256 fingerprint, when the user may trust it.
    public var trustableFingerprint: String?

    public init() {}
}

/// What a failure offers to do about it (a button under the advice).
public enum FailureAction: Equatable, Sendable {
    case trustNewComputerCertificate
    case connectWithWeakerSecurity
    case tryNLAAgain

    public var title: LocalizedText {
        switch self {
        case .trustNewComputerCertificate: "Trust the New Certificate"
        case .connectWithWeakerSecurity: "Connect with Weaker Security"
        case .tryNLAAgain: "Try NLA Again"
        }
    }
}

/// The kind of picture a failure is shown with (each app has its own icons).
public enum FailureSymbol: Equatable, Sendable {
    case untrusted, weakerSecurity, account, time, card, network, problem
}

extension SessionFailure {
    /// The title of the failure, also the connection log's message for it.
    public var title: LocalizedText {
        switch self {
        case .noCertificate: "No certificate found on the card"
        case .wrongPIN: "Wrong PIN"
        case .cardLocked: "The card is locked"
        case .cardRefusedLogin: "The card refused the sign-in"
        case .pinNotOffered: "The PIN must be entered again"
        case .gatewayUnreachable: "The gateway cannot be reached"
        case .gatewayDenied: "The gateway refused the sign-in"
        case .untrustedCertificate: "The gateway's certificate is not trusted"
        case .gatewayCertificateNotPublic: "The gateway's certificate is not publicly trusted"
        case .multipleCertificates: "The card has several sign-in certificates"
        case .unsupportedCardKey: "The card's key type is not supported"
        case .gatewayCertificateChanged: "The gateway's certificate changed"
        case .pinTimedOut: "The PIN was not entered in time"
        case .cardTakenOut: "The card was taken out"
        case .computerUnreachable: "The computer cannot be reached"
        case .securityRefused: "The computer requires stronger connection security"
        case .computerOffersOnlyWeakerSecurity: "The computer offers only weaker connection security"
        case .computerCertificateChanged: "The computer's certificate changed"
        case .notAllowedOnComputer: "Your account may not connect to this computer"
        case .kerberosFailed: "Signing in to the computer with the card failed"
        case .clockSkew:
            #if os(macOS)
                "This Mac's time differs from the domain's"
            #else
                "This computer's time differs from the domain's"
            #endif
        case .domainUnreachable: "The domain could not be reached through the gateway"
        case .computerUnknownToDomain: "The domain does not know this computer"
        case .accountUnknownToDomain: "The domain does not know the card's account"
        case .accountRevoked: "Your account is disabled or locked"
        case .domainNotTrusted:
            #if os(macOS)
                "This Mac does not trust the domain's certificate"
            #else
                "This computer does not trust the domain's certificate"
            #endif
        case .cardCertificateRejected: "The domain refused the card's certificate"
        case .accountDisabled: "Your account is disabled"
        case .accountLockedOut: "Your account is locked"
        case .accountExpired: "Your account has expired"
        case .accountRestricted: "Your account cannot sign in now"
        case .computerNotAllowedByGateway: "The gateway does not allow connecting to this computer"
        case .gatewayTemporarilyUnavailable: "The gateway is temporarily unavailable"
        case .gatewayNoSmartCard: "The gateway does not support signing in with a card"
        case .computerRefused: "The computer refused the connection"
        case .noLicense: "The computer has no remote desktop license"
        case .windowsFailed: "An error in Windows ended the session"
        case .connectionLost: "The connection was interrupted"
        case .sessionTakenOver: "Another connection took over the session"
        case .idleTimeout: "Disconnected after a period of inactivity"
        case .disconnectedByServer: "The computer ended the connection"
        case .clientCrashed(SIGKILL): "The system ended the remote desktop program"
        case .clientCrashed: "The remote desktop program quit unexpectedly"
        case .other: "The connection failed"
        }
    }

    /// What to do about it.
    public func advice(_ context: FailureContext) -> LocalizedText {
        FailureAdvice(failure: self, context: context).text
    }

    /// The button offered with the advice, if any.
    public func action(_ context: FailureContext) -> FailureAction? {
        switch self {
        case .computerCertificateChanged where context.trustableFingerprint != nil: .trustNewComputerCertificate
        case .computerOffersOnlyWeakerSecurity where context.securityWeakened: .connectWithWeakerSecurity
        case .securityRefused where context.requiresFailedNLA: .tryNLAAgain
        default: nil
        }
    }

    public var symbol: FailureSymbol {
        switch self {
        case .untrustedCertificate, .gatewayCertificateNotPublic, .gatewayCertificateChanged,
            .computerCertificateChanged:
            .untrusted
        case .computerOffersOnlyWeakerSecurity: .weakerSecurity
        case .notAllowedOnComputer, .accountDisabled, .accountLockedOut, .accountExpired, .accountRestricted,
            .accountUnknownToDomain, .accountRevoked:
            .account
        case .domainNotTrusted: .untrusted
        case .clockSkew: .time
        case .cardCertificateRejected: .card
        case .gatewayUnreachable, .connectionLost: .network
        case .pinTimedOut, .idleTimeout: .time
        case .wrongPIN, .cardLocked, .cardRefusedLogin, .pinNotOffered, .noCertificate, .multipleCertificates,
            .unsupportedCardKey, .cardTakenOut:
            .card
        case .gatewayDenied, .computerUnreachable, .securityRefused, .kerberosFailed, .sessionTakenOver,
            .disconnectedByServer, .clientCrashed, .other, .domainUnreachable, .computerUnknownToDomain,
            .computerNotAllowedByGateway, .gatewayTemporarilyUnavailable, .gatewayNoSmartCard, .computerRefused,
            .noLicense, .windowsFailed:
            .problem
        }
    }
}

/// The advice for a failure in its context (one long switch, kept apart from `SessionFailure`).
struct FailureAdvice {
    let failure: SessionFailure
    let context: FailureContext

    var text: LocalizedText {
        switch failure {
        case .noCertificate:
            "Remove the card or token, insert it again and try once more."
        case .wrongPIN:
            "The PIN was not accepted. Be careful: after several wrong attempts the card gets locked."
        case .cardRefusedLogin:
            """
            The PIN may have been wrong, or the card or reader failed. Remove the card, insert it again \
            and connect once more. Be careful: after several wrong PINs the card gets locked.
            """
        case .pinNotOffered:
            """
            A wrong PIN was used with the card since you connected, or the PIN was changed. Distanto did not \
            use the one you entered before, so the card does not get locked. Connect again and enter the \
            current PIN.
            """
        case .cardLocked:
            "Too many wrong PINs were entered. Unlock the card with the PUK or contact your IT department."
        case .gatewayUnreachable:
            "Check your internet connection and the gateway address in the connection settings."
        case .gatewayDenied:
            "Your card is not allowed to use this gateway. Contact your IT department."
        case .untrustedCertificate:
            """
            The connection was stopped for your safety. Check the gateway address; if it is correct, \
            contact your IT department.
            """
        case .gatewayCertificateNotPublic:
            """
            Distanto accepts only certificates from public certification authorities. If your organization \
            uses its own certificate, contact your IT department. Otherwise the connection may be \
            intercepted: do not connect and report it to your IT department.
            """
        case .multipleCertificates:
            """
            Choose the certificate to sign in with: Edit Connection, section Advanced. If you do not know which \
            one, contact your IT department.
            """
        case .gatewayCertificateChanged:
            """
            For your safety the connection was not restored with the card. Connect again: Distanto \
            checks the new certificate first.
            """
        case .unsupportedCardKey:
            """
            Distanto can sign in to the gateway only with an RSA key; this card has another type (for \
            example ECC). Contact your IT department.
            """
        case .pinTimedOut:
            "The gateway does not wait long for the PIN. Click Connect and enter the PIN right away."
        case .cardTakenOut:
            "The PIN window closed because the card was taken out of the reader. Insert the card and click Connect."
        case .computerUnreachable where context.computerMayRequireStrongerSecurity:
            """
            The gateway could not reach it. The computer may be turned off, or it now requires stronger \
            connection security: connect again, Distanto then tries it.
            """
        case .computerUnreachable:
            """
            The gateway could not reach it. Check the computer's name in the connection settings for a typo \
            and whether the computer is turned on. Contact your IT department if it persists.
            """
        case .securityRefused where context.requiresFailedNLA:
            """
            It requires network level authentication (NLA), and the sign-in with the card through the \
            gateway failed with it last time, so Distanto did not offer it. Contact your IT department \
            (NLA needs a gateway with a KDC proxy); try NLA again once it is fixed.
            """
        case .securityRefused where context.requiresNLAWithoutAnchor:
            """
            It requires network level authentication (NLA), and the certification authority that issued \
            your card could not be downloaded yet. Connect to your organization's network (or VPN) or the \
            internet and connect again.
            """
        case .securityRefused where context.computerRequires == .nla:
            """
            It requires network level authentication (NLA). Choose Security: Automatic (or NLA) in the \
            connection settings.
            """
        case .securityRefused where context.computerRequires == .tls:
            """
            It requires TLS, not RDP security. Choose Security: Automatic in the connection settings.
            """
        case .securityRefused:
            """
            It requires TLS or NLA. If Security is set to RDP Security, choose Automatic in the connection \
            settings.
            """
        case .computerOffersOnlyWeakerSecurity:
            if context.securityWeakened {
                """
                It used to accept stronger security than it offers now. If its administrator changed this \
                on purpose, connect with weaker security. Otherwise the connection may be intercepted: do not \
                connect and contact your IT department.
                """
            } else {
                """
                It accepts only weaker security than the one set for this connection. Choose Security: \
                Automatic in the connection settings.
                """
            }
        case .computerCertificateChanged:
            if let fingerprint = context.trustableFingerprint {
                """
                It is not the certificate the computer had when you first connected, so the connection was \
                stopped for your safety. Trust the new certificate only if the computer's administrator \
                confirms it was renewed and its SHA-256 fingerprint is \(fingerprint); otherwise contact your \
                IT department.
                """
            } else {
                """
                It is not the certificate the computer had when you first connected, so the connection was \
                stopped for your safety. Trust the new certificate only if the computer's administrator \
                confirms it was renewed; otherwise contact your IT department.
                """
            }
        case .notAllowedOnComputer:
            """
            The computer verified your card, but your account is not allowed to connect to it remotely. \
            Ask the computer's administrator to add you to the Remote Desktop Users.
            """
        case .kerberosFailed, .domainUnreachable, .domainNotTrusted:
            if context.connectsWithoutNLANextTime {
                """
                The computer chose network level authentication (NLA), and the sign-in with the card \
                through the gateway failed. Connect again: Distanto now connects without NLA. Details are \
                in the connection log.
                """
            } else {
                """
                The computer requires network level authentication (NLA), and the sign-in with the card \
                through the gateway failed. Details are in the connection log. Contact your IT department; \
                if the computer allows it, choose Security: TLS in the connection settings.
                """
            }
        case .clockSkew where context.connectsWithoutNLANextTime:
            #if os(macOS)
                """
                Check the date and time in System Settings → General → Date & Time. Connect again: Distanto now \
                connects without NLA.
                """
            #else
                "Check the date and time in the system settings. Connect again: Distanto now connects without NLA."
            #endif
        case .clockSkew:
            #if os(macOS)
                "Check the date and time in System Settings → General → Date & Time, then connect again."
            #else
                "Check the date and time in the system settings, then connect again."
            #endif
        case .computerUnknownToDomain where context.connectsWithoutNLANextTime:
            """
            Check that the connection settings have the computer's full name with its domain (for example \
            pc01.example.com). Connect again: Distanto now connects without NLA.
            """
        case .computerUnknownToDomain:
            "Enter the computer's full name with its domain (for example pc01.example.com) in the connection settings."
        case .accountUnknownToDomain where context.connectsWithoutNLANextTime:
            "Connect again: Distanto now connects without NLA. If it fails, contact your IT department."
        case .accountUnknownToDomain, .accountRevoked, .accountDisabled, .accountLockedOut, .accountExpired,
            .computerRefused, .noLicense:
            "Contact your IT department."
        case .accountRestricted:
            "Your account has a restriction, for example its sign-in hours. Contact your IT department."
        case .cardCertificateRejected:
            "The certificate may be invalid or revoked. Contact your IT department."
        case .computerNotAllowedByGateway:
            """
            Check the computer's full name in the connection settings (for example pc01.example.com). If it is \
            correct, contact your IT department.
            """
        case .gatewayTemporarilyUnavailable:
            "Try again in a while."
        case .gatewayNoSmartCard:
            "Check the gateway address in the connection settings. If it is correct, contact your IT department."
        case .windowsFailed:
            "Connect again. If it happens again, contact your IT department."
        case .connectionLost:
            "Check your internet connection and connect again."
        case .sessionTakenOver:
            "Someone signed in to the computer, or you connected to it from another device."
        case .idleTimeout:
            "The computer ends idle connections. Connect again to continue."
        case .disconnectedByServer:
            """
            An administrator or the computer itself disconnected you (for example before a restart). \
            Try again later or contact your IT department.
            """
        case .clientCrashed(SIGKILL):
            "Connect again."
        case .clientCrashed:
            """
            This is an error in the program. Connect again. If it happens again, please report it and attach \
            the connection log.
            """
        case .other(let code):
            "Details are in the connection log (\(code))."
        }
    }
}
