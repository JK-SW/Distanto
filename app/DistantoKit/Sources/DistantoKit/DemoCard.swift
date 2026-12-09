import Foundation

/// A made-up card instead of the real ones, for screenshots and UI tests (debug builds only):
/// `DISTANTO_DEMO_CARD=<holder>`, and `DISTANTO_DEMO_CARD_STATE=<state>` for a state no real card
/// has at hand (`State`; ready by default).
public struct DemoCard: Equatable, Sendable {
    public enum State: String, CaseIterable, Sendable {
        /// A valid sign-in certificate.
        case ready
        /// It expires within `CardCertificate.expiryWarningDays` (in 10 days).
        case expiring
        /// It has expired.
        case expired
        /// The card has certificates, none for signing in.
        case noCertificate
        /// The system lists the card, its software does not see it (`CardReadiness.needsReinsert`).
        case reinsert
        /// Just inserted, being read.
        case reading
        /// No card in the reader.
        case noCard
        /// A card the card software cannot read (`CardReadiness.unreadableCard`).
        case unreadable
        /// No card software installed (`CardReadiness.noMiddleware`).
        case noMiddleware
    }

    public var holder: String
    public var state: State

    public init(holder: String, state: State = .ready) {
        self.holder = holder
        self.state = state
    }

    public static let holderVariable = "DISTANTO_DEMO_CARD"
    public static let stateVariable = "DISTANTO_DEMO_CARD_STATE"

    /// The demo card the environment asks for, `nil` without `DISTANTO_DEMO_CARD`; an unknown state
    /// is ready.
    public init?(environment: [String: String]) {
        guard let holder = environment[Self.holderVariable] else { return nil }
        self.init(holder: holder, state: environment[Self.stateVariable].flatMap(State.init(rawValue:)) ?? .ready)
    }

    /// Noon of the day `days` days after the day of `date` (the calendar `daysUntilExpiry` counts with).
    static func noon(inDays days: Int, from date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: date)) ?? date
        return calendar.date(byAdding: .hour, value: 12, to: day) ?? day
    }

    /// The certificates the state puts on the card.
    func certificates(at date: Date) -> [CardCertificate] {
        let day: TimeInterval = 24 * 3600
        let (usages, notAfter): ([Data], Date) =
            switch state {
            case .noCard, .reading, .unreadable: ([], date)
            // Noon of the tenth day from today: "10 days" at any time of the day (now + 10 days + 1 h was
            // the eleventh day after 23:00).
            case .expiring: ([CardCertificate.smartCardLogonOID], Self.noon(inDays: 10, from: date))
            case .expired: ([CardCertificate.smartCardLogonOID], date.addingTimeInterval(-day))
            case .noCertificate: ([Self.emailProtectionOID], date.addingTimeInterval(365 * day))
            case .ready, .reinsert, .noMiddleware:
                ([CardCertificate.smartCardLogonOID], date.addingTimeInterval(365 * day))
            }
        guard !usages.isEmpty else { return [] }
        return [
            CardCertificate(
                tokenID: "demo", holderName: holder, sha1: String(repeating: "0", count: 40),
                extendedKeyUsages: usages, notBefore: notAfter.addingTimeInterval(-730 * day), notAfter: notAfter)
        ]
    }

    /// Secure e-mail (1.3.6.1.5.5.7.3.4, DER): a certificate that is not for signing in.
    static let emailProtectionOID = Data([0x2B, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x04])
}
