import Foundation

extension ModuleProblem {
    public var title: LocalizedText {
        switch self {
        case .configuredMissing: "The smart card module set for this connection was not found."
        case .invalidSignature: "The smart card module was changed after it was signed."
        case .unreadable: "The smart card module cannot be read."
        case .needsApproval: "The smart card module is not from a verified publisher."
        }
    }

    public var message: LocalizedText {
        switch self {
        case .configuredMissing:
            "Check the module path in the connection settings (section Advanced), or leave it empty."
        case .invalidSignature:
            "It is not loaded. Install the card software again or contact your IT department."
        case .unreadable:
            """
            Check that the file exists and that you may read it, or install the card software again. \
            A module set in the connection can be changed in its settings.
            """
        case .needsApproval:
            "It gets your PIN and access to the card. Use it only if you got it from your IT department."
        }
    }

    /// Approving a module that is not from a verified publisher (`needsApproval`).
    public enum Approval {
        public static let action: LocalizedText = "Use This Module…"
        public static let question: LocalizedText = "Use a module from an unverified publisher?"
        public static func message(path: String) -> LocalizedText {
            let file = URL(filePath: path).lastPathComponent
            return """
                Distanto cannot verify who made \(file). A harmful \
                module could misuse your PIN and card. Distanto asks again if the file changes.
                """
        }
        public static let confirm: LocalizedText = "Use Module"
        public static let cancel: LocalizedText = "Cancel"
    }
}
