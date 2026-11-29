/// The texts of the PIN dialog (its own process, see `PINDialogEvent`).
public enum PINDialog {
    public static let title: LocalizedText = "Enter the PIN of your smart card"
    public static func signingIn(to host: String) -> LocalizedText { "Signing in to \(host)." }
    /// The label of the PIN field.
    public static let field: LocalizedText = "PIN"
    public static let cancel: LocalizedText = "Cancel"
    public static let signIn: LocalizedText = "Sign In"
}

extension PINPolicy {
    /// What the dialog tells about the attempts left, most urgent first.
    public enum Notice: Equatable, Sendable {
        case locked, finalTry, fewAttempts, lengths(min: Int, max: Int), general

        public var text: LocalizedText {
            switch self {
            case .locked: "The card is locked. Unlock it with the PUK or contact your IT department."
            case .finalTry: "Last attempt! Another wrong PIN locks the card."
            case .fewAttempts: "A wrong PIN was entered before. Only a few attempts remain."
            case .lengths(let min, let max):
                "The PIN has \(min)–\(max) characters. Several wrong attempts lock the card."
            case .general: "Several wrong attempts lock the card."
            }
        }

        public var tone: StatusTone {
            switch self {
            case .locked, .finalTry: .error
            case .fewAttempts: .warning
            case .lengths, .general: .neutral
            }
        }

        /// Shown in bold: the next wrong PIN locks the card.
        public var isEmphasized: Bool { self == .finalTry }
    }

    public var notice: Notice {
        if locked {
            .locked
        } else if finalTry {
            .finalTry
        } else if countLow {
            .fewAttempts
        } else if lengthsKnown {
            .lengths(min: minLength, max: maxLength)
        } else {
            .general
        }
    }
}
