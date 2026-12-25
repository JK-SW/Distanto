import CPKCS11
import Foundation

/// What the app asks the card check process to do (`CardMonitor.checkArgument`), as its arguments.
public struct CardCheckRequest: Equatable, Sendable {
    public var module: String
    /// Resets the cards that do not answer first: after the Mac slept a card may stay mute until it
    /// is reset (or taken out). Cards that answer are left alone.
    public var resetsMuteCards = false
    /// Reads the certificates through the module too, when the system does not give them.
    public var readsCertificates = false

    private static let resetOption = "--reset-mute-cards"
    private static let certificatesOption = "--certificates"

    public init(module: String, resetsMuteCards: Bool = false, readsCertificates: Bool = false) {
        self.module = module
        self.resetsMuteCards = resetsMuteCards
        self.readsCertificates = readsCertificates
    }

    /// `nil` if the arguments (without the executable) do not ask for a card check.
    public init?(arguments: [String]) {
        guard arguments.count >= 2, arguments[0] == CardMonitor.checkArgument else { return nil }
        let options = arguments.dropFirst(2)
        self.init(
            module: arguments[1], resetsMuteCards: options.contains(Self.resetOption),
            readsCertificates: options.contains(Self.certificatesOption))
    }

    public var arguments: [String] {
        [CardMonitor.checkArgument, module] + (resetsMuteCards ? [Self.resetOption] : [])
            + (readsCertificates ? [Self.certificatesOption] : [])
    }

    /// Whether what a check found may come from a mute card: the module sees none, or lists it but
    /// cannot read it (an error of its own, not a check that was stopped or crashed: those are negative).
    func mayNeedReset(_ state: PKCS11CardState) -> Bool {
        switch state {
        case .noToken: true
        case .failed(let code): readsCertificates && code > 0
        case .ready, .moduleNotLoadable: false
        }
    }

    /// Does it in this process (seconds; a card driver may hang) and returns what the app reads.
    public func run() -> String {
        if resetsMuteCards { _ = cg_reset_mute_cards() }
        return readsCertificates
            ? PKCS11CardReading.read(module: module).encoded : PKCS11Probe.probe(module: module).encoded
    }
}
