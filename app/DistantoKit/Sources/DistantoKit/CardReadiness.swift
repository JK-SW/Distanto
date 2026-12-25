public import Foundation

/// How a status reads at a glance (the app gives each a color).
public enum StatusTone: Equatable, Sendable {
    case success, warning, error, info, neutral
}

/// What the system reports about the inserted cards.
public struct InsertedCards: Equatable, Sendable {
    /// All certificates on the inserted cards.
    public var certificates: [CardCertificate]
    /// A card was inserted and is being read.
    public var isReading: Bool
    /// The system lists the card but the middleware's PKCS#11 module does not see it.
    public var needsReinsert: Bool
    /// The card software checks (or is about to check) a sign-in certificate it has not confirmed yet
    /// (after the start or a card put in): it may be the system's (macOS lists it at once), not yet
    /// seen by the module the client signs in with. A check of a confirmed card is not this.
    public var isChecking: Bool
    /// A card is in a reader, but its software found nothing on it (`AppModel.cardUnreadable`).
    public var isUnreadable: Bool
    /// The card software knows the card (`CardMonitor.moduleSeesCard`), also without certificates.
    public var isKnown: Bool

    public init(
        certificates: [CardCertificate] = [], isReading: Bool = false, needsReinsert: Bool = false,
        isChecking: Bool = false, isUnreadable: Bool = false, isKnown: Bool = false
    ) {
        self.certificates = certificates
        self.isReading = isReading
        self.needsReinsert = needsReinsert
        self.isChecking = isChecking
        self.isUnreadable = isUnreadable
        self.isKnown = isKnown
    }
}

/// Whether the smart card software is installed and a card with a sign-in certificate is inserted.
public enum CardReadiness: Equatable, Sendable {
    case moduleProblem(ModuleProblem)
    case noMiddleware
    case needsReinsert
    /// `expiresInDays`: the certificate expires within `CardCertificate.expiryWarningDays`.
    /// `renewedOnCard`: the connection is set to an older certificate although a renewed one,
    /// which does not expire soon, is on the card.
    case ready(CardCertificate, expiresInDays: Int?, renewedOnCard: Bool = false)
    /// The card with this sign-in certificate is being checked: ready once the check ends (Connect
    /// works meanwhile and waits for it). `expiresInDays` as for `ready`.
    case checking(CardCertificate, expiresInDays: Int?)
    case expired
    case reading
    /// A card is in a reader, but the card software cannot read it (most likely not this card's).
    case unreadableCard
    case noCard
    case noSignInCertificate

    /// The state to tell, in the order the problems are worth telling: what keeps the card from
    /// being used at all first.
    /// - Parameter signInCertificate: the certificate the selected connection would sign in with.
    public static func evaluate(
        moduleProblem: ModuleProblem?, hasMiddleware: Bool, cards: InsertedCards,
        signInCertificate: CardCertificate?, at date: Date
    ) -> CardReadiness {
        if let moduleProblem { return .moduleProblem(moduleProblem) }
        if !hasMiddleware { return .noMiddleware }
        if cards.needsReinsert { return .needsReinsert }
        if let signInCertificate {
            // The one the connection signs in with (chosen in its settings, or the newest).
            let days = signInCertificate.expiryWarning(at: date)
            // A certificate that expires soon is warned about meanwhile too.
            if cards.isChecking { return .checking(signInCertificate, expiresInDays: days) }
            let newest = CardCertificate.signInCertificate(in: cards.certificates, at: date)
            let renewed =
                days != nil && newest != nil && newest != signInCertificate && newest?.expiryWarning(at: date) == nil
            return .ready(signInCertificate, expiresInDays: days, renewedOnCard: renewed)
        }
        if CardCertificate.allLogonCertificatesExpired(cards.certificates, at: date) { return .expired }
        if cards.isReading { return .reading }
        if cards.isUnreadable, cards.certificates.isEmpty { return .unreadableCard }
        return cards.certificates.isEmpty && !cards.isKnown ? .noCard : .noSignInCertificate
    }

    public var tone: StatusTone {
        switch self {
        case .moduleProblem(.invalidSignature), .moduleProblem(.unreadable): .error
        case .moduleProblem, .noMiddleware, .needsReinsert, .unreadableCard, .expired, .noSignInCertificate: .warning
        case .ready(_, let days, _): days == nil ? .success : .warning
        case .reading: .info
        case .checking(_, let days): days == nil ? .neutral : .warning
        case .noCard: .neutral
        }
    }

    /// The welcome screen's card step: a spinner while the card is read or checked.
    public var stepTone: StatusTone {
        if case .checking = self { return .info }
        return tone
    }

    /// The sign-in certificate, when the card has one (ready, or being checked).
    public var certificate: CardCertificate? {
        switch self {
        case .ready(let certificate, _, _), .checking(let certificate, _): certificate
        default: nil
        }
    }
}
