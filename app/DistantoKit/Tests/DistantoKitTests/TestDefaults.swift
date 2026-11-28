import Foundation
import Testing

/// Preferences of their own for one test (`UserDefaults(suiteName:)`), kept in a file in the
/// temporary directory: a suite named by a path is stored there, not in ~/Library/Preferences,
/// where the preferences daemon may write an empty file again after the test removed it.
enum TestDefaults {
    static func make() throws -> (defaults: UserDefaults, name: String) {
        let name = FileManager.default.temporaryDirectory
            .appending(path: "distanto-tests-\(UUID().uuidString)").path(percentEncoded: false)
        return (try #require(UserDefaults(suiteName: name)), name)
    }

    static func remove(_ name: String) {
        UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(atPath: name + ".plist")
    }
}
