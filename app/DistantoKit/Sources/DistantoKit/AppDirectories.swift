public import Foundation

/// Where Distanto keeps its data (connections, FreeRDP configuration).
public enum AppDirectories {
    /// Overrides the data directory in Debug builds; the UI tests run each test with an empty one,
    /// so they never touch the user's connections. A release build ignores it: the connections
    /// (including the card module path) always come from the user's own directory.
    public static let dataDirectoryVariable = "DISTANTO_DATA_DIR"

    /// `~/Library/Application Support/Distanto` on macOS, `$XDG_CONFIG_HOME/distanto` (by default
    /// `~/.config/distanto`) on Linux, or (Debug builds only) the directory in `DISTANTO_DATA_DIR`.
    public static func data(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> URL {
        if usesTestData(environment: environment), let path = environment[dataDirectoryVariable] {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        #if os(macOS)
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            return support.appending(path: "Distanto", directoryHint: .isDirectory)
        #else
            return xdg("XDG_CONFIG_HOME", default: ".config", environment: environment)
                .appending(path: "distanto", directoryHint: .isDirectory)
        #endif
    }

    /// Logs of the last connections: `~/Library/Logs/Distanto` on macOS, `$XDG_STATE_HOME/distanto/logs`
    /// (by default `~/.local/state/distanto/logs`) on Linux.
    public static func logs(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        #if os(macOS)
            FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/Distanto")
        #else
            xdg("XDG_STATE_HOME", default: ".local/state", environment: environment)
                .appending(path: "distanto/logs", directoryHint: .isDirectory)
        #endif
    }

    /// Creates a folder of Distanto that only the user may open (with the missing ones above it):
    /// the connections and logs name computers, and the usual `umask` lets others read new files.
    static func createPrivate(_ directory: URL) throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        makePrivate(directory)
    }

    /// Closes a folder an older version left open to others. One that cannot be changed stays usable.
    static func makePrivate(_ directory: URL) {
        let path = directory.path(percentEncoded: false)
        let permissions = try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        guard let permissions, permissions & 0o077 != 0 else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
    }

    /// An XDG base directory: the variable when it holds an absolute path (the specification says to
    /// ignore a relative one), otherwise its default in the home directory (`HOME`).
    static func xdg(_ variable: String, default relative: String, environment: [String: String]) -> URL {
        if let path = environment[variable], path.hasPrefix("/") {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        let home =
            environment["HOME"].flatMap { $0.hasPrefix("/") ? URL(filePath: $0, directoryHint: .isDirectory) : nil }
            ?? FileManager.default.homeDirectoryForCurrentUser
        return home.appending(path: relative, directoryHint: .isDirectory)
    }

    /// The data directory is the test one from `DISTANTO_DATA_DIR` (Debug builds only).
    public static func usesTestData(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        #if DEBUG
            environment[dataDirectoryVariable]?.hasPrefix("/") == true
        #else
            false
        #endif
    }
}
