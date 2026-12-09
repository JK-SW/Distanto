import Foundation
import Testing

@testable import DistantoKit

struct SmokeTestTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "distanto-smoke-\(UUID().uuidString)")

    func office(_ name: String = "Office") throws -> ConnectionProfile {
        ConnectionProfile(
            name: name, computer: try HostAddress(parsing: "pc01.corp.example"),
            gateway: try HostAddress(parsing: "rdg.example.com"), security: .automatic)
    }

    /// The user's connections in `directory/user/profiles.json` and a run directory with `spec`.
    func makeTest(_ spec: String, profiles: [ConnectionProfile], selected: UUID? = nil) throws -> SmokeTest {
        let user = directory.appending(path: "user/profiles.json")
        try ProfileStore(fileURL: user).save(profiles: profiles, selectedID: selected ?? profiles.first?.id)
        let run = directory.appending(path: "run")
        try FileManager.default.createDirectory(at: run, withIntermediateDirectories: true)
        let text = spec.replacingOccurrences(of: "$PROFILES", with: user.path)
        try Data(text.utf8).write(to: run.appending(path: "spec.json"))
        return try SmokeTest.load(directory: run)
    }

    @Test func specDefaults() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let test = try makeTest(#"{"profilesFile": "$PROFILES"}"#, profiles: [office()])
        #expect(test.spec.storedPIN)
        #expect(test.spec.profile == nil)
        #expect(test.spec.settleSeconds == 3)
        #expect(test.spec.waitForSignInSeconds == 0)
        #expect(test.overrides == nil)
    }

    @Test func overridesNestedDottedAndRemoved() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var base = try office()
        base.display.scale = 125
        base.display.windowSize = .init(width: 1440, height: 900)
        let test = try makeTest(
            #"""
            {"profilesFile": "$PROFILES", "profile": "Office",
             "overrides": {"security": "nla", "display": {"mode": "fullScreen"}, "display.scale": 150,
                           "display.windowSize": null, "redirection.clipboard": false}}
            """#, profiles: [try office("Other"), base])
        let profile = try test.profile()
        #expect(profile.name == "Office")
        #expect(profile.id == base.id)
        #expect(profile.security == .nla)
        #expect(profile.display.mode == .fullScreen)
        #expect(profile.display.scale == 150)
        #expect(profile.display.windowSize == nil)
        #expect(profile.redirection.clipboard == false)
        #expect(profile.computer == base.computer)  // untouched
    }

    @Test func connectionCarriedInTheSpec() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let test = try makeTest(
            #"""
            {"connection": {"name": "Office", "computer": "pc01.corp.example", "gateway": "rdg.example.com"},
             "overrides": {"security": "rdp"}}
            """#, profiles: [])
        let profile = try test.profile()
        #expect(profile.name == "Office")
        #expect(profile.gateway?.description == "rdg.example.com")
        #expect(profile.security == .rdp)
        // An address is kept in lowercase: as written, it is the same.
        let upper = try makeTest(
            #"""
            {"connection": {"name": "Office", "computer": "pc01.corp.example"},
             "overrides": {"computer": "PC02.Corp.Example"}}
            """#,
            profiles: [])
        #expect(try upper.profile().computer.description == "pc02.corp.example")
        let none = try makeTest("{}", profiles: [])
        #expect(throws: SmokeTest.Problem.noConnection) { try none.profile() }
        let broken = try makeTest(#"{"connection": {"name": "Office"}}"#, profiles: [])
        #expect(throws: SmokeTest.Problem.self) { try broken.profile() }
    }

    @Test func selectedConnectionByDefault() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let other = try office("Other")
        let test = try makeTest(#"{"profilesFile": "$PROFILES"}"#, profiles: [try office(), other], selected: other.id)
        #expect(try test.profile().name == "Other")
    }

    @Test func problemsAreReported() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let missing = try makeTest(#"{"profilesFile": "$PROFILES", "profile": "Home"}"#, profiles: [office()])
        #expect(throws: SmokeTest.Problem.noSuchProfile("Home")) { try missing.profile() }
        // A misspelt value would be read as the default (automatic): the test would test something else.
        let invalid = try makeTest(
            #"{"profilesFile": "$PROFILES", "overrides": {"security": "rc5"}}"#, profiles: [office()])
        #expect(throws: SmokeTest.Problem.self) { try invalid.profile() }
        let none = try makeTest(#"{"profilesFile": "$PROFILES"}"#, profiles: [])
        #expect(throws: SmokeTest.Problem.self) { try none.profile() }
        #expect(throws: SmokeTest.Problem.self) { try SmokeTest.load(directory: directory.appending(path: "nowhere")) }
    }

    @Test func preparesTheOnlyConnectionInTheDataDirectory() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let test = try makeTest(
            #"{"profilesFile": "$PROFILES", "overrides": {"security": "rdp"}}"#, profiles: [office(), office("B")])
        let prepared = try test.prepare()
        let loaded = ProfileStore(fileURL: test.dataDirectory.appending(path: "profiles.json")).load()
        #expect(loaded.profiles == [prepared])
        #expect(loaded.selectedID == prepared.id)
        #expect(prepared.security == .rdp)
    }

    @Test func theClientGetsWhatItsPINDialogNeeds() {
        let filter = "WLOG_FILTER"
        let stored = SmokeTest(directory: URL(filePath: "/tmp/run"), spec: .init())
        #expect(
            stored.clientEnvironment == [
                SmokeTest.variable: "/tmp/run", SmokeTest.storedPINVariable: "stored",
                filter: SmokeTest.clientLogFilter,
            ])
        let manual = SmokeTest(directory: URL(filePath: "/tmp/run"), spec: .init(storedPIN: false))
        #expect(manual.clientEnvironment == [SmokeTest.variable: "/tmp/run", filter: SmokeTest.clientLogFilter])
    }

    /// The smart card data dumps contain the PIN the remote computer sends to the card.
    @Test func theBarsLayoutIsTheOnlyExtraLog() {
        #expect(SmokeTest.clientLogFilter == "com.freerdp.client.sdl.bar:DEBUG")
        #expect(!SmokeTest.clientLogFilter.contains("scard"))
    }

    @Test func onlyWithAnAbsolutePath() {
        #expect(SmokeTest.current(environment: [SmokeTest.variable: "relative/dir"]) == nil)
        #expect(SmokeTest.current(environment: [:]) == nil)
    }

    @Test(.usesPreferences) func testPreferencesKeepOnlyTheModuleApprovals() throws {
        let (user, userName) = try TestDefaults.make()
        defer { TestDefaults.remove(userName) }
        let (_, suite) = try TestDefaults.make()
        defer { TestDefaults.remove(suite) }
        ModuleApprovals(hashes: ["/lib/module.so": "abc"]).save(in: user)
        user.set(false, forKey: SessionOptions.Key.keepConnection)
        let defaults = try #require(SmokeTest.makeDefaults(approvalsFrom: user, domain: userName, suite: suite))
        #expect(ModuleApprovals(savedIn: defaults, domain: suite) == ModuleApprovals(hashes: ["/lib/module.so": "abc"]))
        #expect(defaults.object(forKey: SessionOptions.Key.keepConnection) == nil)
    }

    @Test func resultExitStatus() {
        #expect(SmokeResult(outcome: .connected).exitStatus == 0)
        #expect(SmokeResult(outcome: .failed).exitStatus == 1)
        #expect(SmokeResult(outcome: .notRun).exitStatus == 2)
        #expect(SmokeResult(outcome: .pinRejected).exitStatus == 3)
    }

    @Test func signInMarkerIsGuardedByTheIntegrationTest() {
        #expect(ConnectionLog.logMarkers.contains(SmokeRunner.signedInMarker))
    }

    @Test func storedPINDeletedUnlessKnownToBeRight() {
        func action(sent: Bool = true, accepted: Bool = false, card: Bool = false, earlier: Bool = false)
            -> SmokeRunner.StoredPINAction
        {
            SmokeRunner.storedPINAction(sent: sent, accepted: accepted, refusedByCard: card, acceptedEarlier: earlier)
        }
        #expect(action(sent: false) == .nothing)
        #expect(action(accepted: true) == .nothing)
        #expect(action() == .delete)  // never accepted: maybe wrong
        #expect(action(earlier: true) == .keep)  // accepted earlier in the run: the attempt broke off
        #expect(action(card: true, earlier: true) == .delete)  // the card refused it
    }

    @Test func gatewayAcceptanceStaysKnownAfterTheSessionEnds() {
        var parser = SessionLogParser()
        _ = parser.consume("[INFO] - [rdg_auth]: smart card ready for RD Gateway authentication")
        #expect(!parser.gatewayAccepted)
        _ = parser.consume("[INFO] - [rdg_auth]: RD Gateway smart card authentication done")
        _ = parser.consume("[ERROR] - [x]: ERRCONNECT_SECURITY_NEGO_CONNECT_FAILED")
        _ = parser.processExited(status: 1)
        #expect(parser.gatewayAccepted)
    }

    #if os(Linux)
        @Test func pinFileOnlyWhenPrivate() throws {
            let url = FileManager.default.temporaryDirectory.appending(path: "distanto-pin-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: url) }
            try Data("1234\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            #expect(SmokePINStore.privateFile(at: url) == .found("1234"))
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
            #expect(SmokePINStore.privateFile(at: url) == nil)
        }
    #endif

    @Test func storedPINOnlyForAFingerprint() {
        #expect(SmokePINStore.isSHA1(String(repeating: "a1", count: 20)))
        #expect(!SmokePINStore.isSHA1(String(repeating: "A1", count: 20)))
        #expect(!SmokePINStore.isSHA1("abc"))
        #expect(!SmokePINStore.isSHA1(String(repeating: "a", count: 39) + ";"))
    }
}

struct SmokePINTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "distanto-smoke-pin-\(UUID().uuidString)")
    let certificate = "ABCDEF0123"
    let good = PINPolicy(minLength: 4, maxLength: 8)

    func test(storedPIN: Bool = true) throws -> SmokeTest {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return SmokeTest(directory: directory, spec: .init(storedPIN: storedPIN))
    }

    var environment: [String: String] {
        [SmokeTest.storedPINVariable: "stored", FreeRDPCommand.certificateVariable: certificate]
    }

    func answer(
        _ test: SmokeTest?, environment: [String: String]? = nil, policy: PINPolicy? = nil, stored: String? = "1234"
    ) -> Result<String, SmokePIN.Refusal> {
        SmokePIN.answer(
            environment: environment ?? self.environment, test: test,
            policy: { $0 == "abcdef0123" ? (policy ?? good) : nil },
            lookup: { $0 == "abcdef0123" ? (stored.map { .found($0) } ?? .notStored) : .notStored })
    }

    @Test func answersOnceOnly() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let test = try test()
        #expect(answer(test) == .success("1234"))
        #expect(answer(test) == .failure(.askedAgain))
        let notes = try String(contentsOf: test.pinNotesURL, encoding: .utf8)
        #expect(!notes.contains("1234"))
        #expect(notes.split(separator: "\n").count == 2)
        #expect(notes.contains(SmokePIN.answeredNote))
    }

    @Test func notWithoutTheTestOrItsMark() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(answer(nil) == .failure(.notAsked))
        #expect(answer(try test(storedPIN: false)) == .failure(.notAsked))
        let unmarked = [FreeRDPCommand.certificateVariable: certificate]
        #expect(answer(try test(), environment: unmarked) == .failure(.notAsked))
        let otherValue = [SmokeTest.storedPINVariable: "1", FreeRDPCommand.certificateVariable: certificate]
        #expect(answer(try test(), environment: otherValue) == .failure(.notAsked))
        #expect(!SmokePIN.isAsked(otherValue))  // the dialog then shows as usual
        #expect(SmokePIN.isAsked(environment))
    }

    @Test func namesTheCertificateWithoutAStoredPIN() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let test = try test()
        #expect(answer(test, stored: nil) == .failure(.notStored))
        #expect(try String(contentsOf: test.pinNotesURL, encoding: .utf8).contains("certificate abcdef0123"))
    }

    @Test func aStoreThatCannotBeReadIsNotAMissingPIN() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let test = try test()
        let result = SmokePIN.answer(
            environment: environment, test: test, policy: { _ in good },
            lookup: { _ in .unavailable("security: keychain locked") })
        #expect(result == .failure(.storeUnavailable))
        let notes = try String(contentsOf: test.pinNotesURL, encoding: .utf8)
        #expect(notes.contains("keychain locked"))
        #expect(!notes.contains("no PIN is stored"))
    }

    struct Case {
        var policy: PINPolicy?
        var environment: [String: String]?
        var stored: String?
        var refusal: SmokePIN.Refusal
    }

    @Test func refusesUnsafeCards() throws {
        let cases = [
            Case(policy: PINPolicy(minLength: 4, maxLength: 8, countLow: true), stored: "1234", refusal: .attemptsLow),
            Case(policy: PINPolicy(minLength: 4, maxLength: 8, finalTry: true), stored: "1234", refusal: .attemptsLow),
            Case(policy: PINPolicy(minLength: 4, maxLength: 8, locked: true), stored: "1234", refusal: .cardLocked),
            Case(stored: nil, refusal: .notStored),
            Case(stored: "12", refusal: .storedPINInvalid),  // not a PIN this card accepts
            Case(environment: [SmokeTest.storedPINVariable: "stored"], stored: "1234", refusal: .noCertificate),
        ]
        for item in cases {
            defer { try? FileManager.default.removeItem(at: directory) }
            let result = answer(try test(), environment: item.environment, policy: item.policy, stored: item.stored)
            #expect(result == .failure(item.refusal))
        }
        defer { try? FileManager.default.removeItem(at: directory) }
        let other = [SmokeTest.storedPINVariable: "stored", FreeRDPCommand.certificateVariable: "FFFF"]
        #expect(answer(try test(), environment: other) == .failure(.unknownCard))  // another card
    }
}
