public import Foundation

/// Where Distanto keeps its data (connections, FreeRDP configuration).
public enum AppDirectories {
    /// Overrides the data directory in Debug builds; the UI tests run each test with an empty one,
    /// so they never touch the user's connections. A release build ignores it: the connections
    /// (including the card module path) always come from the user's own directory.
    public static let dataDirectoryVariable = "DISTANTO_DATA_DIR"

    /// `~/Library/Application Support/Distanto`, or (Debug builds only) the directory in
    /// `DISTANTO_DATA_DIR`.
    public static func data(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> URL {
        if usesTestData(environment: environment), let path = environment[dataDirectoryVariable] {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return support.appending(path: "Distanto", directoryHint: .isDirectory)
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
