public import Foundation

/// The selected connection at a glance: the card, the gateway and the sign-in certificate, each
/// with its state (the texts are in `ConnectionSummary+Texts.swift`).
public struct ConnectionSummary: Equatable, Sendable {
    public enum Kind: Sendable { case card, gateway, certificate }

    public enum Value: Equatable, Sendable {
        /// The card holder or the gateway's address.
        case name(String)
        /// The card is not ready: its state (`CardReadiness.summary`).
        case card(CardReadiness)
        /// The connection has no gateway.
        case notSet
        case validUntil(Date)

        /// Not a value but a state ("Not set", "No card"): shown dimmed.
        public var isState: Bool {
            switch self {
            case .card, .notSet: true
            case .name, .validUntil: false
            }
        }
    }

    /// A colored mark, with a word when the value alone does not say it.
    public struct Mark: Equatable, Sendable {
        public enum Word: Equatable, Sendable {
            case ready, reachable, unreachable
            /// The card is being checked (`CardReadiness.checking`).
            case checking
            /// The certificate expires soon (`CardReadiness.expiryShort`).
            case expiry(CardReadiness)
        }

        public let tone: StatusTone
        public let word: Word?

        /// The colored dot before the word: not while the card is checked (a spinner is there).
        public var hasDot: Bool { word != .checking }
    }

    public struct Row: Equatable, Sendable {
        public let kind: Kind
        public let value: Value
        public let mark: Mark?
    }

    public let rows: [Row]

    /// `gateway`: the result of the gateway check to show (`GatewayReachability.shown`).
    public init(profile: ConnectionProfile, readiness: CardReadiness, gateway: GatewayReachability?) {
        var rows = [Self.card(readiness), Self.gateway(profile.gateway, status: gateway)]
        if let notAfter = readiness.certificate?.notAfter {
            let mark = readiness.expiryShort == nil ? nil : Mark(tone: .warning, word: .expiry(readiness))
            rows.append(Row(kind: .certificate, value: .validUntil(notAfter), mark: mark))
        }
        self.rows = rows
    }

    private static func card(_ readiness: CardReadiness) -> Row {
        if case .checking(let certificate, _) = readiness {
            return Row(kind: .card, value: .name(certificate.holderName), mark: Mark(tone: .neutral, word: .checking))
        }
        guard case .ready(let certificate, _, _) = readiness else {
            // A problem has a mark; reading or no card is said by the value alone.
            let mark = [.neutral, .info].contains(readiness.tone) ? nil : Mark(tone: readiness.tone, word: nil)
            return Row(kind: .card, value: .card(readiness), mark: mark)
        }
        // Orange with a certificate that expires soon, like the card in the sidebar.
        return Row(kind: .card, value: .name(certificate.holderName), mark: Mark(tone: readiness.tone, word: .ready))
    }

    private static func gateway(_ address: HostAddress?, status: GatewayReachability?) -> Row {
        guard let address else { return Row(kind: .gateway, value: .notSet, mark: Mark(tone: .warning, word: nil)) }
        let mark: Mark? =
            switch status {
            case .reachable?: Mark(tone: .success, word: .reachable)
            case .unreachable?: Mark(tone: .warning, word: .unreachable)
            case nil: nil
            }
        return Row(kind: .gateway, value: .name(address.description), mark: mark)
    }
}
