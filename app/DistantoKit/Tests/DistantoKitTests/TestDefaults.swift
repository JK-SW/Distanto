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

extension Trait where Self == UsesPreferences {
    /// The test uses preferences (`UserDefaults`): such tests take turns.
    static var usesPreferences: Self { UsesPreferences() }
}

/// `UserDefaults` of swift-corelibs-foundation (Linux) loses values when instances are used at the
/// same time, even instances of different suites; so tests that use preferences take turns.
struct UsesPreferences: TestTrait, TestScoping {
    private static let turns = Turns()

    func provideScope(
        for _: Test, testCase _: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        try await Self.turns.run(function)
    }

    private actor Turns {
        private var busy = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func run(_ body: @Sendable () async throws -> Void) async throws {
            if busy {
                await withCheckedContinuation { waiting.append($0) }  // its turn is handed over
            } else {
                busy = true
            }
            defer {
                if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
            }
            try await body()
        }
    }
}
