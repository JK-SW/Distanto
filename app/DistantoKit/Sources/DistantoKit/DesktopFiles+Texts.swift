/// What a Linux desktop shows about the app before it runs: its menu entry and the software centre
/// (`DesktopFiles`).
extension DesktopFiles {
    /// One line under the name (AppStream: short, no period at the end).
    public static let summary: LocalizedText = "Remote desktop with smart card sign-in"
    /// The software centre's description, one paragraph each.
    public static let description: [LocalizedText] = [
        """
        Distanto connects to a remote computer through an RD Gateway that requires signing in with a smart \
        card or token.
        """,
        """
        Save your connections, insert the card, enter its PIN and the remote desktop opens. Before connecting, \
        Distanto checks the card, the gateway and the computer's certificate, and explains every problem with \
        a recommended step.
        """,
    ]

    /// The type of `.rdp` files in the file manager (`application/x-rdp`; macOS: Windows App's name).
    public static let rdpFileType: LocalizedText = "Remote Desktop connection"

    /// The summary in a language of the catalog.
    func summary(_ language: String) -> String {
        catalog.string(Self.summary, language: language)
    }

    /// The `.rdp` files' type in a language of the catalog.
    func rdpFileType(_ language: String) -> String {
        catalog.string(Self.rdpFileType, language: language)
    }

    /// The description's paragraphs in a language of the catalog.
    func description(_ language: String) -> [String] {
        Self.description.map { catalog.string($0, language: language) }
    }
}
