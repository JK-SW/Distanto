public import Foundation
public import Observation

/// The connection editor of both apps: a profile as an editable form, its validation and what the
/// form shows (the texts are in `ProfileEditor+Texts.swift`).
@MainActor
@Observable
public final class ProfileEditor: Identifiable {
    public let id: UUID
    public let isNew: Bool
    /// Pre-filled from an `.rdp` file: the user is warned to check where it connects to.
    public let isImported: Bool

    public var name: String
    public var computer: String
    public var gateway: String
    public var displayMode: DisplaySettings.Mode
    /// `nil` = automatic size.
    public var windowSize: WindowSize?
    /// `nil` = follows the display.
    public var scale: Int?
    /// Full screen: `nil` = the main display.
    public var fullScreenDisplay: DisplayChoice?
    public var clipboard: Bool
    public var audio: Bool
    public var scrollLikeThisMac: Bool
    public var pkcs11Module: String
    /// `nil` = automatic (newest valid certificate on the card).
    public var certificateSHA1: String?
    public var security: ConnectionSecurity
    public var windowsSignIn: WindowsSignIn
    public var keepSessionActive: Bool
    /// The hidden setting offers keeping an idle session active (`SessionOptions`).
    public let keepSessionActiveAvailable: Bool

    /// `keepSessionActiveAvailable`: `SessionOptions.keepSessionActiveAvailable(in:)` of the app's settings.
    public init(
        profile: ConnectionProfile?, defaultName: String, isNew: Bool? = nil, isImported: Bool = false,
        keepSessionActiveAvailable: Bool
    ) {
        id = profile?.id ?? UUID()
        self.isNew = isNew ?? (profile == nil)
        self.isImported = isImported
        name = profile?.name ?? defaultName
        computer = profile?.computer.description ?? ""
        gateway = profile?.gateway?.description ?? ""
        displayMode = profile?.display.mode ?? DisplaySettings().mode
        windowSize = profile?.display.windowSize
        scale = profile?.display.validScale  // an invalid stored value means Automatic
        fullScreenDisplay = profile?.display.fullScreenDisplay
        clipboard = profile?.redirection.clipboard ?? true
        audio = profile?.redirection.audio ?? true
        scrollLikeThisMac = profile?.input.scrollLikeThisMac ?? true
        pkcs11Module = profile?.pkcs11Module ?? ""
        certificateSHA1 = profile?.certificateSHA1
        security = profile?.security ?? .automatic
        windowsSignIn = profile?.windowsSignIn ?? .smartCard
        keepSessionActive = profile?.keepSessionActive ?? false
        self.keepSessionActiveAvailable = keepSessionActiveAvailable
    }

    /// Editor for a profile read from an `.rdp` file: new, but pre-filled.
    public convenience init(importing profile: ConnectionProfile, keepSessionActiveAvailable: Bool) {
        self.init(
            profile: profile, defaultName: profile.name, isNew: true, isImported: true,
            keepSessionActiveAvailable: keepSessionActiveAvailable)
    }

    public var nameIsValid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    public var computerError: HostAddress.ParseError? {
        Self.validate(computer)
    }

    /// Distanto connects only through an RD Gateway (see `FreeRDPCommand.BuildError.gatewayRequired`).
    public var gatewayError: HostAddress.ParseError? {
        Self.validate(gateway)
    }

    /// The module path as saved.
    private var trimmedModule: String { pkcs11Module.trimmingCharacters(in: .whitespaces) }

    public var moduleIsValid: Bool {
        trimmedModule.isEmpty || FreeRDPCommand.isUsableModulePath(trimmedModule)
    }

    /// Anything in the advanced settings differs from the default.
    public var usesAdvancedSettings: Bool {
        certificateSHA1 != nil || security != .automatic || windowsSignIn != .smartCard
            || (keepSessionActiveAvailable && keepSessionActive) || !trimmedModule.isEmpty
    }

    public var canSave: Bool { nameIsValid && computerError == nil && gatewayError == nil && moduleIsValid }

    /// The edited profile, or `nil` while the input is invalid.
    public func makeProfile() -> ConnectionProfile? {
        guard canSave, let computer = try? HostAddress(parsing: computer) else { return nil }
        guard let gateway = try? HostAddress(parsing: gateway) else { return nil }
        return ConnectionProfile(
            id: id,
            name: name.trimmingCharacters(in: .whitespaces),
            computer: computer,
            gateway: gateway,
            pkcs11Module: trimmedModule.isEmpty ? nil : trimmedModule,
            certificateSHA1: certificateSHA1,
            display: .init(
                mode: displayMode, windowSize: displayMode == .window ? windowSize : nil, scale: scale,
                fullScreenDisplay: fullScreenDisplay),  // kept for full screen, ignored otherwise
            redirection: .init(clipboard: clipboard, audio: audio),
            input: .init(scrollLikeThisMac: scrollLikeThisMac),
            security: security,
            windowsSignIn: windowsSignIn,
            keepSessionActive: keepSessionActive)
    }

    // MARK: - What the form shows

    /// The initial window size: only for a window.
    public var showsWindowSize: Bool { displayMode == .window }

    /// The display for full screen: only with more than one display, or when the chosen one is
    /// not connected now (so it can be changed back).
    public func showsFullScreenDisplay(connectedDisplays: Int) -> Bool {
        displayMode == .fullScreen && (connectedDisplays > 1 || fullScreenDisplay != nil)
    }

    /// Window sizes to offer: the presets that fit the screen, and the current size first if it is
    /// another one (e.g. from an .rdp file).
    public func windowSizes(fitting fits: (WindowSize) -> Bool) -> [WindowSize] {
        var sizes = WindowSize.presets.filter(fits)
        if let current = windowSize, !sizes.contains(current) { sizes.insert(current, at: 0) }
        return sizes
    }

    /// Scales to offer: the presets, and the current scale if it is another valid one (a profile
    /// edited by hand).
    public var scales: [Int] {
        var scales = DisplaySettings.scalePresets
        if let current = scale, !scales.contains(current) {
            scales.append(current)
            scales.sort()
        }
        return scales
    }

    /// Certificates to offer: the valid sign-in certificates of the inserted card (whatever is chosen).
    public static func certificates(on card: [CardCertificate], at date: Date) -> [CardCertificate] {
        CardCertificate.signInCandidates(in: card, at: date)
    }

    /// The chosen certificate is not among `offered` (another card is inserted): it is still shown.
    public func chosenCertificateIsMissing(from offered: [CardCertificate]) -> Bool {
        guard let chosen = certificateSHA1 else { return false }
        return !offered.contains { $0.sha1 == chosen }
    }

    private static func validate(_ text: String) -> HostAddress.ParseError? {
        do {
            _ = try HostAddress(parsing: text)
            return nil
        } catch {
            return error
        }
    }
}
