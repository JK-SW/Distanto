public import Foundation

// The texts of the connection editor, in the order the form shows them.

extension ProfileEditor {
    /// The sections of the form, in their order.
    public enum Section: CaseIterable, Sendable {
        /// Only for a connection imported from an .rdp file.
        case importedConnection
        case connection
        case display
        case sharingAndInput
        /// Closed unless the connection uses one of its settings (`usesAdvancedSettings`).
        case advanced

        public var title: LocalizedText {
            switch self {
            case .importedConnection: "Check the imported connection"
            case .connection: "Connection"
            case .display: "Display"
            case .sharingAndInput: "Sharing and Input"
            case .advanced: "Advanced"
            }
        }

        public var footer: LocalizedText? {
            switch self {
            case .connection: "You get both addresses from your IT department or from its .rdp file."
            case .advanced: "Change these only if you need to or your IT department tells you so."
            case .importedConnection, .display, .sharingAndInput: nil
            }
        }

        /// The state of a section that opens and closes (`advanced`), for accessibility.
        public static func openState(_ isOpen: Bool) -> LocalizedText {
            isOpen ? "Shown" : "Hidden"
        }
    }

    /// The fields of the form.
    public enum Field: CaseIterable, Sendable {
        case name, computer, gateway
        case showAs, windowSize, fullScreenDisplay, scale
        case clipboard, audio, scrollDirection
        case certificate, security, windowsSignIn, keepSessionActive, module

        public var title: LocalizedText {
            switch self {
            case .name: "Name"
            case .computer: "Computer"
            case .gateway: "Gateway"
            case .showAs: "Show as"
            case .windowSize: "Initial window size"
            case .fullScreenDisplay: "Show on"
            case .scale: "Scale"
            case .clipboard: "Clipboard"
            case .audio: Self.audioTitle
            case .scrollDirection: Self.scrollTitle
            case .certificate: "Sign-in certificate"
            case .security: "Security"
            case .windowsSignIn: "Sign in to Windows"
            case .keepSessionActive: "Keep the session active when idle"
            case .module: "PKCS#11 module"
            }
        }

        #if os(macOS)
            private static let audioTitle: LocalizedText = "Play sound on this Mac"
            private static let scrollTitle: LocalizedText = "Scroll in the same direction as on this Mac"
        #else
            private static let audioTitle: LocalizedText = "Play sound on this computer"
            private static let scrollTitle: LocalizedText = "Scroll in the same direction as on this computer"
        #endif

        /// Shown in an empty field.
        public var placeholder: LocalizedText? {
            switch self {
            case .computer: "pc01.example.com"
            case .gateway: "rdg.example.com"
            case .module: "Automatic"
            default: nil
            }
        }

        /// The explanation (a tooltip on macOS); the security field's depends on the form (`securityHelp`).
        public var help: LocalizedText? {
            switch self {
            case .fullScreenDisplay: "The display the remote desktop opens on in full screen."
            case .scale: "Size of text and apps on the remote desktop."
            case .certificate: "Choose a certificate only if your card holds several valid sign-in certificates."
            case .windowsSignIn:
                """
                Choose user name and password if Windows on this computer does not accept \
                the card. The card still signs you in to the gateway.
                """
            case .module: "Leave empty unless your IT department tells you otherwise."
            default: nil
            }
        }
    }

    /// The warning above an imported connection.
    public static let importWarning: LocalizedText = """
        Connect only to addresses you got from your IT department. While connected, the \
        remote computer can use your smart card.
        """

    /// What the security choices mean, sentence by sentence (without the PIN promise when Windows
    /// asks for a password).
    public var securityHelp: [LocalizedText] {
        let automatic: LocalizedText = "Automatic uses the strongest security the computer accepts and remembers it."
        guard windowsSignIn == .smartCard else { return [automatic] }
        return [automatic, "With NLA you do not enter the PIN a second time when signing in to Windows."]
    }

    /// Below the Windows sign-in choice.
    public var windowsSignInNote: LocalizedText? {
        guard windowsSignIn == .password else { return nil }
        return """
            Windows shows its sign-in screen and asks for your password. The card still \
            signs you in to the gateway and stays available in Windows.
            """
    }

    /// Below the choice to keep the session active (shown with it).
    #if os(macOS)
        public static let keepSessionActiveNote: LocalizedText = """
            Bypasses the idle limits set in Windows: the session is neither disconnected nor \
            locked while you are away. Turn it on only where it is necessary and your IT \
            department allows it. Lock your Mac when you leave.
            """
    #else
        public static let keepSessionActiveNote: LocalizedText = """
            Bypasses the idle limits set in Windows: the session is neither disconnected nor \
            locked while you are away. Turn it on only where it is necessary and your IT \
            department allows it. Lock your computer when you leave.
            """
    #endif

    // MARK: - Validation

    /// A message below a field: advice (an empty field) or an error that blocks saving.
    public struct Message: Equatable, Sendable {
        public let text: LocalizedText
        public let isError: Bool
    }

    public var computerMessage: Message? {
        Self.message(computerError, empty: "Enter the address of your work computer.")
    }

    public var gatewayMessage: Message? {
        Self.message(gatewayError, empty: "Enter the address of the RD Gateway.")
    }

    /// Shown also while the advanced settings are closed: it blocks saving.
    public var moduleMessage: Message? {
        guard !moduleIsValid else { return nil }
        return Message(text: "Enter the full path of the module, starting with /, without commas.", isError: true)
    }

    /// Above the buttons while the same connection exists already (`sameConnection`).
    public var sameConnectionMessage: LocalizedText? {
        sameConnection.map { "The connection \($0.name) has the same settings. Change something besides the name." }
    }

    private static func message(_ error: HostAddress.ParseError?, empty: LocalizedText) -> Message? {
        switch error {
        case nil: nil
        case .empty: Message(text: empty, isError: false)
        case .invalidHost:
            Message(text: "Enter a name like pc01.example.com, without spaces or other characters.", isError: true)
        case .invalidPort:
            Message(text: "The port after the colon must be a number between 1 and 65535.", isError: true)
        }
    }

    // MARK: - Choices

    public static let automatic: LocalizedText = "Automatic"

    /// "Automatic (80 % of the screen)".
    public static func automaticWindowSize(locale: Locale) -> LocalizedText {
        "Automatic (\(percent(ScreenMetrics.defaultWindowPercent, locale: locale)) of the screen)"
    }

    nonisolated public static func percent(_ scale: Int, locale: Locale) -> String {
        (Double(scale) / 100).formatted(.percent.locale(locale))
    }

    public static let mainDisplay: LocalizedText = "Main display"

    public static func display(_ option: ConnectedDisplay.Option) -> LocalizedText {
        option.isConnected ? .verbatim(option.name) : "\(option.name) (not connected)"
    }

    public static let automaticCertificate: LocalizedText = "Automatic (newest valid)"
    public static let certificateNotOnCard: LocalizedText = "Certificate not on the inserted card"

    /// "Jan Novák – valid until 1 Dec 2027".
    public static func certificate(_ certificate: CardCertificate, locale: Locale) -> LocalizedText {
        guard let notAfter = certificate.notAfter else { return .verbatim(certificate.holderName) }
        let day = notAfter.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
        return "\(certificate.holderName) – valid until \(day)"
    }

    // MARK: - Buttons

    public enum Action: CaseIterable, Sendable {
        /// Only for a saved connection; asks first (`deleteQuestion`).
        case delete
        /// Only for a saved connection, disabled after a change (`canDuplicate`, `duplicateHelp`).
        case duplicate
        case cancel
        /// Disabled while the form is invalid (`canSave`).
        case save
        /// The confirmation of `delete`.
        case confirmDelete

        public var title: LocalizedText {
            switch self {
            case .delete: "Delete Connection…"
            case .duplicate: "Duplicate"
            case .cancel: "Cancel"
            case .save: "Save"
            case .confirmDelete: "Delete"
            }
        }
    }

    /// Why Duplicate is disabled; `nil` while it works.
    public var duplicateHelp: LocalizedText? { canDuplicate ? nil : "Save the changes first." }

    nonisolated public static func deleteQuestion(_ profile: ConnectionProfile) -> LocalizedText {
        "Delete the connection \(profile.name)?"
    }
}

extension DisplaySettings.Mode {
    public var title: LocalizedText {
        switch self {
        case .window: "Window"
        case .fullScreen: "Full screen"
        case .allDisplays: "Full screen on all displays"
        }
    }
}

extension WindowsSignIn {
    public var title: LocalizedText {
        switch self {
        case .smartCard: "With the card"
        case .password: "With user name and password"
        }
    }
}

extension ConnectionSecurity {
    /// Automatic says the method it remembered: "Automatic (NLA)".
    public func title(remembered: SecurityMethod?) -> LocalizedText {
        switch self {
        case .automatic:
            switch remembered {
            case nil: "Automatic"
            case .nla?: "Automatic (\("NLA"))"
            case .tls?: "Automatic (\("TLS"))"
            case .rdp?: "Automatic (RDP Security)"
            }
        case .nla: "NLA"
        case .tls: "TLS"
        case .rdp: "RDP Security"
        }
    }
}
