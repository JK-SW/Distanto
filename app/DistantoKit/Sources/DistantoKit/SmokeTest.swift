#if DEBUG
    public import Foundation

    /// Debug builds: a connection test without the user at the computer (`scripts/smoke-test.sh`).
    ///
    /// The script makes a run directory with `spec.json` and starts the debug app with
    /// `DISTANTO_SMOKE_TEST=<directory>` and `DISTANTO_DATA_DIR=<directory>/data`. The app then connects
    /// with the connection the spec carries (`connection`: the same for every machine, from the Mac that
    /// runs the test) or one of this machine's (`profilesFile`), changed as the spec says (`overrides`),
    /// in that empty data directory, its own preferences and log files – the user's connections, remembered security,
    /// stored computer certificates and logs stay untouched – and reports in `result.json`
    /// (`SmokeRunner`). With `storedPIN` the PIN dialog answers with the PIN of a test token the user
    /// stored (`SmokePIN`), else the user types it.
    public struct SmokeTest: Sendable {
        public static let variable = "DISTANTO_SMOKE_TEST"
        /// In the environment of the app, the client and so the PIN dialog: answer with the stored PIN.
        /// Only a mark: the PIN itself is never in the environment or on a command line.
        public static let storedPINVariable = "DISTANTO_SMOKE_PIN"
        /// Where the Linux connection bar's buttons are (patch 0030, a line at each change), for the
        /// test to click them; on top of the client's own filters (`FreeRDPCommand.logFilters`).
        public static let clientLogFilter = "com.freerdp.client.sdl.bar:DEBUG"
        /// The preferences of a test run (its connection options and module approvals, never the user's).
        public static let defaultsSuite = "io.github.jk-sw.distanto.smoke"
        /// Where the user stores a test token's PIN (macOS keychain, GNOME keyring): this service, with
        /// the token certificate's SHA-1 (lowercase hex) as the account / attribute `card`.
        public static let pinService = "distanto-smoke-pin"

        public struct Spec: Codable, Equatable, Sendable {
            /// The user's `profiles.json` the connection is taken from, when the spec carries none.
            public var profilesFile: String?
            /// The connection's name in `profilesFile`; `nil` = the selected one.
            public var profile: String?
            /// The PIN dialog answers with the stored PIN (else it is shown).
            public var storedPIN: Bool
            /// After the desktop shows, how long to wait before the screenshot (the login screen draws).
            public var settleSeconds: Double
            /// The whole attempt, from the start to the result.
            public var timeoutSeconds: Double
            /// How long the script may take for the screenshot (it waits for the desktop window, up to a minute,
            /// and may then switch the window and take more).
            public var captureSeconds: Double
            /// After the desktop shows, how long to wait for Windows to sign in (NLA signs in with the card);
            /// 0: not waited for (with RDP security or TLS Windows shows its sign-in screen).
            public var waitForSignInSeconds: Double
            /// Full screen on this display of the ones the connection's settings offer (0: the first);
            /// `nil` keeps the connection's choice.
            public var fullScreenDisplayIndex: Int?

            public init(
                profilesFile: String? = nil, profile: String? = nil, storedPIN: Bool = true, settleSeconds: Double = 3,
                timeoutSeconds: Double = 420, captureSeconds: Double = 150, waitForSignInSeconds: Double = 0,
                fullScreenDisplayIndex: Int? = nil
            ) {
                self.profilesFile = profilesFile
                self.profile = profile
                self.storedPIN = storedPIN
                self.settleSeconds = settleSeconds
                self.timeoutSeconds = timeoutSeconds
                self.captureSeconds = captureSeconds
                self.waitForSignInSeconds = waitForSignInSeconds
                self.fullScreenDisplayIndex = fullScreenDisplayIndex
            }

            public init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                let defaults = Spec()
                profilesFile = try container.decodeIfPresent(String.self, forKey: .profilesFile)
                profile = try container.decodeIfPresent(String.self, forKey: .profile)
                storedPIN = try container.decodeIfPresent(Bool.self, forKey: .storedPIN) ?? defaults.storedPIN
                settleSeconds =
                    try container.decodeIfPresent(Double.self, forKey: .settleSeconds) ?? defaults.settleSeconds
                timeoutSeconds =
                    try container.decodeIfPresent(Double.self, forKey: .timeoutSeconds) ?? defaults.timeoutSeconds
                captureSeconds =
                    try container.decodeIfPresent(Double.self, forKey: .captureSeconds) ?? defaults.captureSeconds
                waitForSignInSeconds =
                    try container.decodeIfPresent(Double.self, forKey: .waitForSignInSeconds)
                    ?? defaults.waitForSignInSeconds
                fullScreenDisplayIndex = try container.decodeIfPresent(Int.self, forKey: .fullScreenDisplayIndex)
            }
        }

        public enum Problem: Error, Equatable, CustomStringConvertible {
            case unreadableSpec(String)
            case noProfiles(String)
            case noConnection
            case noSuchProfile(String)
            case invalidOverrides(String)

            public var description: String {
                switch self {
                case .unreadableSpec(let reason): "cannot read spec.json: \(reason)"
                case .noProfiles(let file): "no connections in \(file)"
                case .noConnection: "the spec has neither a connection nor a profiles file"
                case .noSuchProfile(let name): "no connection named \(name)"
                case .invalidOverrides(let reason): "the overrides do not make a connection: \(reason)"
                }
            }
        }

        public let directory: URL
        public let spec: Spec
        /// The changes to the connection, as JSON: an object with the keys of `ConnectionProfile`, nested
        /// (`{"display": {"scale": 150}}`) or dotted (`{"display.scale": 150}`); `null` removes a value.
        public let overrides: Data?
        /// The connection to test, as `profiles.json` holds one (JSON; `id` may be left out).
        public let connection: Data?

        public init(directory: URL, spec: Spec, overrides: Data? = nil, connection: Data? = nil) {
            self.directory = directory
            self.spec = spec
            self.overrides = overrides
            self.connection = connection
        }

        /// The test asked for in the environment (Debug builds only; a release build never runs one).
        public static func current(environment: [String: String] = ProcessInfo.processInfo.environment) -> SmokeTest? {
            #if DEBUG
                guard let path = environment[variable], path.hasPrefix("/") else { return nil }
                return try? load(directory: URL(filePath: path, directoryHint: .isDirectory))
            #else
                return nil
            #endif
        }

        /// Prepares the test asked for in the environment before the app reads its data (`prepare`).
        /// A test that cannot run writes why in its result and ends the app (status 2).
        public static func prepareIfAsked(environment: [String: String] = ProcessInfo.processInfo.environment)
            -> SmokeTest?
        {
            #if DEBUG
                guard let path = environment[variable], path.hasPrefix("/") else { return nil }
                let directory = URL(filePath: path, directoryHint: .isDirectory)
                do {
                    let test = try load(directory: directory)
                    // The app reads its data (also the client's settings, remembered security) from there.
                    guard
                        environment[AppDirectories.dataDirectoryVariable].map({
                            URL(filePath: $0).standardizedFileURL.path
                        }
                        )
                            == test.dataDirectory.standardizedFileURL.path
                    else {
                        throw Problem.unreadableSpec(
                            "\(AppDirectories.dataDirectoryVariable) must be \(test.dataDirectory.path)")
                    }
                    _ = try test.prepare()
                    return test
                } catch {
                    let result = SmokeResult(outcome: .notRun, problem: "\(error)")
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    try? encoder.encode(result).write(to: directory.appending(path: "result.json"))
                    exit(result.exitStatus)
                }
            #else
                return nil
            #endif
        }

        public static func load(directory: URL) throws -> SmokeTest {
            let data: Data
            do {
                data = try Data(contentsOf: directory.appending(path: "spec.json"))
            } catch {
                throw Problem.unreadableSpec(error.localizedDescription)
            }
            do {
                let spec = try JSONDecoder().decode(Spec.self, from: data)
                let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let overrides = try object?["overrides"].map { try JSONSerialization.data(withJSONObject: $0) }
                let connection = try object?["connection"].map { try JSONSerialization.data(withJSONObject: $0) }
                return SmokeTest(directory: directory, spec: spec, overrides: overrides, connection: connection)
            } catch {
                throw Problem.unreadableSpec("\(error)")
            }
        }

        /// For the client's environment, so its PIN dialog (`SmokePIN`) finds the test: the client gets only
        /// the variables it needs (`FreeRDPCommand.processEnvironment`), not the app's.
        public var clientEnvironment: [String: String] {
            var environment = [Self.variable: directory.path, "WLOG_FILTER": Self.clientLogFilter]
            if spec.storedPIN { environment[Self.storedPINVariable] = "stored" }
            return environment
        }

        public var dataDirectory: URL { directory.appending(path: "data", directoryHint: .isDirectory) }
        public var logFiles: SessionLogFiles {
            SessionLogFiles(directory: directory.appending(path: "logs", directoryHint: .isDirectory))
        }
        /// Written by `SmokeRunner` when it ends.
        public var resultURL: URL { directory.appending(path: "result.json") }
        /// Written when the desktop has settled: the script takes the screenshot, then writes `captured`.
        public var readyURL: URL { directory.appending(path: "ready.json") }
        public var capturedURL: URL { directory.appending(path: "captured") }
        /// Why the PIN dialog did not answer (never the PIN), and that it answered once.
        public var pinNotesURL: URL { directory.appending(path: "pin.txt") }
        /// The certificates whose stored PIN the gateway accepted in this run on this machine (the
        /// variants' common directory): such a PIN is right.
        public var acceptedPINsURL: URL { directory.deletingLastPathComponent().appending(path: "pin-accepted") }

        /// The user's connection with the overrides applied.
        public func profile() throws -> ConnectionProfile {
            if let connection {
                do {
                    guard var object = try JSONSerialization.jsonObject(with: connection) as? [String: Any] else {
                        throw Problem.invalidOverrides("the connection is not a JSON object")
                    }
                    if object["id"] == nil { object["id"] = UUID().uuidString }
                    let base = try JSONDecoder().decode(
                        ConnectionProfile.self, from: JSONSerialization.data(withJSONObject: object))
                    return try Self.apply(overrides, to: base)
                } catch let problem as Problem {
                    throw problem
                } catch {
                    throw Problem.invalidOverrides("the connection: \(error)")
                }
            }
            guard let path = spec.profilesFile else { throw Problem.noConnection }
            let loaded = ProfileStore(fileURL: URL(filePath: path)).load()
            guard !loaded.profiles.isEmpty else { throw Problem.noProfiles(path) }
            let base: ConnectionProfile
            if let name = spec.profile {
                guard let named = loaded.profiles.first(where: { $0.name == name }) else {
                    throw Problem.noSuchProfile(name)
                }
                base = named
            } else {
                base = loaded.profiles.first { $0.id == loaded.selectedID } ?? loaded.profiles[0]
            }
            return try Self.apply(overrides, to: base)
        }

        static func apply(_ overrides: Data?, to profile: ConnectionProfile) throws -> ConnectionProfile {
            guard let overrides else { return profile }
            do {
                guard let changes = try JSONSerialization.jsonObject(with: overrides) as? [String: Any],
                    var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any]
                else { throw Problem.invalidOverrides("not a JSON object") }
                for (key, value) in changes {
                    set(value, at: key.split(separator: ".").map(String.init), in: &object)
                }
                let data = try JSONSerialization.data(withJSONObject: object)
                let result = try JSONDecoder().decode(ConnectionProfile.self, from: data)
                // A profile reads values it does not know as a default (`automatic`): a misspelt
                // override would test something else, unnoticed.
                guard let saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(result)) as? [String: Any]
                else { throw Problem.invalidOverrides("not a JSON object") }
                for (path, wanted) in leaves(of: changes) where !(wanted is NSNull) {
                    guard let got = value(at: path, in: saved), sameJSON(got, wanted) else {
                        throw Problem.invalidOverrides("\(path.joined(separator: ".")): \(wanted) is not a valid value")
                    }
                }
                return result
            } catch let problem as Problem {
                throw problem
            } catch {
                throw Problem.invalidOverrides("\(error)")
            }
        }

        /// Every value of the overrides with its path (dotted keys split, objects descended).
        private static func leaves(of object: [String: Any], prefix: [String] = []) -> [([String], Any)] {
            object.flatMap { key, value -> [([String], Any)] in
                let path = prefix + key.split(separator: ".").map(String.init)
                if let inner = value as? [String: Any] { return leaves(of: inner, prefix: path) }
                return [(path, value)]
            }
        }

        /// Compared as JSON text (Foundation on Linux has no common equality for these values); texts
        /// without case and surrounding spaces, as a connection keeps addresses (`HostAddress`).
        private static func sameJSON(_ first: Any, _ second: Any) -> Bool {
            if let first = first as? String, let second = second as? String {
                let plain = { (text: String) in text.trimmingCharacters(in: .whitespaces).lowercased() }
                return plain(first) == plain(second)
            }
            let text = { (value: Any) in try? JSONSerialization.data(withJSONObject: [value], options: .sortedKeys) }
            return text(first).map { $0 == text(second) } ?? false
        }

        private static func value(at path: [String], in object: [String: Any]) -> Any? {
            guard let key = path.first else { return nil }
            if path.count == 1 { return object[key] }
            return (object[key] as? [String: Any]).flatMap { value(at: Array(path.dropFirst()), in: $0) }
        }

        /// Sets `value` at the path; objects are merged key by key, `null` removes the key.
        private static func set(_ value: Any, at path: [String], in object: inout [String: Any]) {
            guard let key = path.first else { return }
            if path.count > 1 {
                var inner = object[key] as? [String: Any] ?? [:]
                set(value, at: Array(path.dropFirst()), in: &inner)
                object[key] = inner
            } else if value is NSNull {
                object[key] = nil
            } else if let changes = value as? [String: Any], var inner = object[key] as? [String: Any] {
                for (innerKey, innerValue) in changes { set(innerValue, at: [innerKey], in: &inner) }
                object[key] = inner
            } else {
                object[key] = value
            }
        }

        /// Writes the connection (the only one, selected) into the empty data directory, before the app
        /// reads it.
        public func prepare() throws -> ConnectionProfile {
            let profile = try profile()
            try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
            try ProfileStore(fileURL: dataDirectory.appending(path: "profiles.json"))
                .save(profiles: [profile], selectedID: profile.id)
            return profile
        }

        /// Empty preferences of the test run, with the user's approvals of card modules copied (else a
        /// module from an unverified publisher would wait for an approval nobody gives).
        /// - Parameter domain: the domain of `user` (approvals are read from the saved domain only).
        public static func makeDefaults(
            approvalsFrom user: UserDefaults, domain: String, suite: String = defaultsSuite
        ) -> UserDefaults? {
            guard let defaults = UserDefaults(suiteName: suite) else { return nil }
            defaults.removePersistentDomain(forName: suite)
            ModuleApprovals(savedIn: user, domain: domain).save(in: defaults)
            defaults.synchronize()  // read back from the saved domain (`ModuleApprovals`), also on Linux
            return defaults
        }
    }

    extension AppPlatform {
        /// Debug builds: a smoke test asked for in the environment (`SmokeTest`) gets its connection, its
        /// own preferences and log files – never the user's – and the client the variables its PIN dialog
        /// needs. Called by every platform before the model reads anything; nothing in a release build.
        public mutating func useSmokeTestIfAsked() {
            #if DEBUG
                guard let test = SmokeTest.prepareIfAsked() else { return }
                session.logFiles = test.logFiles
                clientDebugEnvironment.merge(test.clientEnvironment) { _, test in test }
                if let own = SmokeTest.makeDefaults(approvalsFrom: defaults, domain: preferencesDomain) {
                    defaults = own
                    preferencesDomain = SmokeTest.defaultsSuite
                }
            #endif
        }
    }
#endif

#if !DEBUG
    extension AppPlatform {
        /// A release build never runs a smoke test (none of its code is built in).
        public mutating func useSmokeTestIfAsked() {}
    }
#endif
