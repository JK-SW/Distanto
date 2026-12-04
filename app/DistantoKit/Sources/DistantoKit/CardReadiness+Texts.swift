// What the apps say about the card. The texts and their translations are in the app's string
// catalog; both apps show these, so they read the same on every platform.
extension CardReadiness {
    /// A few words for the card in the sidebar.
    public var summary: LocalizedText {
        switch self {
        case .moduleProblem(.needsApproval): "Card module needs approval"
        case .moduleProblem(.configuredMissing): "Card module not found"
        case .moduleProblem: "Card module cannot be used"
        case .noMiddleware: "Card software missing"
        case .needsReinsert: "Insert the card again"
        case .ready(_, nil, _): "Card ready"
        case .ready: "Certificate expires soon"
        case .expired: "Certificate expired"
        case .reading: "Reading the card…"
        case .unreadableCard: "Card cannot be read"
        case .checking: Self.checking
        case .noCard: "No card"
        case .noSignInCertificate: "No sign-in certificate"
        }
    }

    /// What the notice and the welcome screen say; for a ready card, when its certificate expires soon.
    public var title: LocalizedText {
        switch self {
        case .noMiddleware: "No smart card software found"
        case .needsReinsert: "The card is not available to sign in."
        case .ready(_, 0, _), .checking(_, 0): "The sign-in certificate expires today."
        case .ready(_, let days?, _), .checking(_, let days?): "The sign-in certificate expires in \(days) days."
        case .expired: "The sign-in certificate on the card has expired."
        case .noCard: "Insert your card or token."
        case .unreadableCard: "The inserted card cannot be read."
        case .noSignInCertificate: "The inserted card has no certificate for signing in."
        // A module problem is explained with the module's path and what to do (the app's own view).
        case .moduleProblem, .ready, .reading, .checking: summary
        }
    }

    /// A few words when the certificate expires soon (the overview's Certificate row).
    public var expiryShort: LocalizedText? {
        switch self {
        case .ready(_, 0, _), .checking(_, 0): "Expires today"
        case .ready(_, let days?, _), .checking(_, let days?): "Expires in \(days) days"
        default: nil
        }
    }

    /// What to do about it.
    public var advice: LocalizedText? {
        switch self {
        case .noMiddleware: "Install the software for your card – your IT department can help you with it."
        case .needsReinsert: "Remove the card or token and insert it again."
        case .unreadableCard:
            """
            If it is your sign-in card, install the software for it – your IT department can help you with it. \
            Or remove the card and insert it again.
            """
        case .ready(_, .some, true):
            "A renewed certificate is on the card: choose it in the connection settings (section Advanced)."
        case .ready(_, .some, false), .checking(_, .some): "Ask your IT department to renew it in time."
        case .expired: "Contact your IT department to renew it."
        default: nil
        }
    }

    /// Above the card's state in the sidebar when no card holder is known.
    public static let tileTitle: LocalizedText = "Smart Card"
    /// While the card software checks the card (`CardReadiness.reading` while it is read).
    public static let checking: LocalizedText = "Checking the card…"

    /// Nothing to tell while the card is ready (apart from a certificate that expires soon) or read.
    public var needsNotice: Bool {
        switch self {
        case .ready(_, nil, _), .reading, .checking(_, nil): false
        default: true
        }
    }
}
