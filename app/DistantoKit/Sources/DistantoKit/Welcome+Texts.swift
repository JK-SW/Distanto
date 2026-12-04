public import Foundation

/// The first start: no connection is set up yet.
public enum Welcome {
    public static let title: LocalizedText = "Welcome to Distanto"
    public static let subtitle: LocalizedText = "Connect to your work computer with your smart card."
    public static let setUpStep: LocalizedText = "Set up the connection"
    public static let setUpStepDetail: LocalizedText =
        "Your IT department gives you the addresses of the computer and the gateway."
    public static let setUp: LocalizedText = "Set Up Connection"

    /// The first step: a card that can sign in, or what is missing.
    public struct CardStep: Equatable, Sendable {
        public let title: LocalizedText
        /// Below the title.
        public let detail: LocalizedText?
        /// The detail says the certificate expires soon (shown in orange).
        public let detailIsWarning: Bool
        public let advice: LocalizedText?
        /// Instead of the advice: the link to the card software (`CardReadiness.downloadMiddleware`).
        public let offersMiddlewareDownload: Bool

        /// `locale`: of the language the texts are shown in (`Locale.texts(in:)`), for the date.
        public init(_ readiness: CardReadiness, locale: Locale, timeZone: TimeZone = .current) {
            var detail: LocalizedText?
            var warning = false
            var advice = readiness.advice
            switch readiness {
            case .ready(let certificate, let days, _):
                title = "Card ready: \(certificate.holderName)"
                if days != nil {
                    detail = readiness.title
                    warning = true
                } else if let notAfter = certificate.notAfter {
                    let day = Date.FormatStyle(date: .long, time: .omitted, locale: locale, timeZone: timeZone)
                    detail = "Certificate valid until \(day.format(notAfter))"
                }
            case .checking(let certificate, let days):
                title = "Checking the card: \(certificate.holderName)"
                if days != nil {
                    detail = readiness.title
                    warning = true
                }
            default:
                title = readiness.title
                if readiness == .noMiddleware { advice = nil }
            }
            self.detail = detail
            detailIsWarning = warning
            self.advice = advice
            offersMiddlewareDownload = readiness == .noMiddleware
        }
    }
}
