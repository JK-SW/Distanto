import Foundation

/// A problem the app reports in an alert (the texts are in the app's views).
public enum AppAlert: Identifiable, Hashable, Sendable {
    /// The file could not be read or backed up; nothing is saved over it.
    case profilesNotReadable
    /// Nothing could be read; the file was moved to `backup`.
    case profilesUnreadable(backup: String)
    /// Some connections could not be read; the file as it was is in `backup`.
    case profilesPartlyUnreadable(skipped: Int, backup: String)
    case profilesFromNewerVersion
    case profilesNotSaved
    case rdpUnreadable
    /// A file opened from outside while a connection starts or runs.
    case rdpDuringConnection
    /// A file opened from outside while the connection editor is open.
    case rdpWhileEditing
    case noMiddleware
    case clientMissing
    case clientSettingsNotSaved
    case modulePathUnusable
    case gatewayMissing
    /// The connection is set to NLA, but Kerberos cannot be used for it (no domain in the
    /// computer's name, or the certification authority of the card is not known).
    case nlaUnavailable

    public var id: Self { self }

    /// The alert for a problem while loading the connections; paths are shown with `~`.
    public init(_ problem: ProfileStore.LoadProblem) {
        func shown(_ url: URL) -> String {
            let path = url.path(percentEncoded: false)
            let home = NSHomeDirectory()
            guard path == home || path.hasPrefix(home + "/") else { return path }
            return "~" + path.dropFirst(home.count)
        }
        self =
            switch problem {
            case .unreadable(let backup): .profilesUnreadable(backup: shown(backup))
            case .partlyUnreadable(let skipped, let backup):
                .profilesPartlyUnreadable(skipped: skipped, backup: shown(backup))
            case .newerVersion: .profilesFromNewerVersion
            case .notSaved: .profilesNotReadable
            }
    }

    /// The alert for a client command that cannot be built.
    public init(_ error: FreeRDPCommand.BuildError) {
        self =
            switch error {
            case .gatewayRequired: .gatewayMissing
            case .invalidModulePath: .modulePathUnusable
            }
    }
}
