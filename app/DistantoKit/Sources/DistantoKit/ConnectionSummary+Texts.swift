public import Foundation

extension ConnectionSummary.Kind {
    public var label: LocalizedText {
        switch self {
        case .card: "Card"
        case .gateway: "Gateway"
        case .certificate: "Certificate"
        }
    }
}

extension ConnectionSummary.Value {
    /// `locale`: of the language the texts are shown in (`Locale.texts(in:)`), so the date matches them.
    public func text(locale: Locale, timeZone: TimeZone = .current) -> LocalizedText {
        switch self {
        case .name(let name): .verbatim(name)
        case .card(let readiness): readiness.summary
        case .notSet: "Not set"
        case .validUntil(let date):
            "Valid until \(Self.day(date, locale: locale, timeZone: timeZone))"
        }
    }

    private static func day(_ date: Date, locale: Locale, timeZone: TimeZone) -> String {
        Date.FormatStyle(date: .long, time: .omitted, locale: locale, timeZone: timeZone).format(date)
    }
}

extension ConnectionSummary.Mark.Word {
    public var text: LocalizedText? {
        switch self {
        case .ready: "Ready"
        case .reachable: "Reachable"
        case .unreachable: "Unreachable"
        case .checking: "Checking…"
        case .expiry(let readiness): readiness.expiryShort
        }
    }
}
