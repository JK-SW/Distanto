import Foundation
import Testing

@testable import DistantoKit

/// The app's state with a platform the test controls: connections in a temporary folder,
/// preferences in a test domain (the tests take turns), no card, no network and no client.
@MainActor
struct AppModelTests {
    @MainActor
    final class Recorder {
        var opened: [URL] = []
        var network: (@MainActor (String) -> Void)?
        var probed: [HostAddress] = []
    }

    let directory: URL
    let defaults: UserDefaults
    let defaultsName: String
    let recorder = Recorder()

    init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "app-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        (defaults, defaultsName) = try TestDefaults.make()
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
        TestDefaults.remove(defaultsName)
    }

    var store: ProfileStore { ProfileStore(fileURL: directory.appending(path: "profiles.json")) }

    /// - Parameters:
    ///   - demoCard: shown instead of the real cards; `modules`: card software found installed.
    func model(
        gatewayAnswers: GatewayReachability? = nil, demoCard: DemoCard? = nil,
        modules: [PKCS11ModuleLocator.Middleware] = [],
        newVersions: (current: String, download: () async -> String?)? = nil
    ) -> AppModel {
        let recorder = recorder
        let session = SessionPlatform(
            preventSleep: { nil }, observePINDialogs: { _ in }, closePINDialog: { _ in }, logger: .none,
            logFiles: SessionLogFiles(directory: directory.appending(path: "logs")))
        let cards = CardPlatform(
            readCertificates: { [] }, watch: { _ in nil }, checkExecutable: nil, logger: .none, demoCard: demoCard)
        let platform = AppPlatform(
            session: session, cards: cards, profiles: store, securityMemory: SecurityMemory(defaults: defaults),
            clientConfig: FreeRDPClientConfig(directory: directory.appending(path: "FreeRDP")), defaults: defaults,
            preferencesDomain: defaultsName,
            // The listed card software counts as installed; otherwise a module must be on disk.
            moduleLocator: modules.isEmpty
                ? PKCS11ModuleLocator(candidates: [])
                : PKCS11ModuleLocator(candidates: modules, isUsable: { _ in true }),
            client: directory.appending(path: "no-client"),
            kerberosPlugins: directory.appending(path: "plugins"),
            askPass: { AskPassCommand(executable: URL(filePath: "/bin/false"), arguments: [$0]) }, screen: { nil },
            displays: { [] }, newConnectionName: { "Můj počítač" },
            titleBarControls: { TitleBarControls { $0.key } }, disconnectQuestion: { DisconnectQuestion { $0.key } },
            probeGateway: { gateway in
                await MainActor.run { recorder.probed.append(gateway) }
                return gatewayAnswers ?? .reachable
            }, findRootCA: { _ in nil }, open: { recorder.opened.append($0) },
            watchNetwork: { report in
                recorder.network = report
                return nil
            },
            skipsGatewayCheck: gatewayAnswers == nil, logger: .none)
        var withVersions = platform
        withVersions.newVersions = newVersions
        return AppModel(platform: withVersions)
    }

    @Test(.usesPreferences) func savesTheConnectionsAndReadsThemAgain() throws {
        defer { cleanUp() }
        let model = model()
        #expect(model.profiles.isEmpty && model.alert == nil)
        model.beginNewProfile()
        #expect(model.editing?.name == "Můj počítač")
        let profile = ConnectionProfile(
            name: "Office", computer: try HostAddress(parsing: "pc01.example.com"),
            gateway: try HostAddress(parsing: "rdg.example.com"))
        model.save(profile)
        #expect(model.editing == nil && model.selectedProfile == profile)

        let again = self.model()
        #expect(again.profiles == [profile] && again.selectedProfile == profile)
        again.delete(profile)
        #expect(self.model().profiles.isEmpty)
    }

    @Test(.usesPreferences) func aFileThatIsNotLocalIsNotImported() {
        defer { cleanUp() }
        let model = model()
        model.cannotImportRDP(named: "office.rdp")
        #expect(model.alert == .rdpUnreadable && model.editing == nil)
    }

    @Test(.usesPreferences) func noFileIsImportedWhileConnecting() throws {
        defer { cleanUp() }
        let model = model()
        let file = directory.appending(path: "office.rdp")
        try "full address:s:pc01.example.com\r\n".write(to: file, atomically: true, encoding: .utf8)
        model.isPreparingConnection = true  // the file was chosen while a connection started
        model.importRDP(from: file)
        model.cannotImportRDP(named: "other.rdp")
        #expect(model.editing == nil && model.alert == nil)
        model.isPreparingConnection = false
        model.importRDP(from: file)
        #expect(model.editing?.computer == "pc01.example.com")
    }

    @Test(.usesPreferences) func aFileOpenedFromOutsideTellsWhyItWaits() throws {
        defer { cleanUp() }
        let model = model()
        let file = directory.appending(path: "office.rdp")
        try "full address:s:pc01.example.com\r\n".write(to: file, atomically: true, encoding: .utf8)
        model.isPreparingConnection = true
        model.open(rdpFile: file)
        #expect(model.editing == nil && model.alert == .rdpDuringConnection)
        model.isPreparingConnection = false
        model.alert = nil
        model.isImportingRDP = true  // Import's file dialog was open
        model.open(rdpFile: file)
        #expect(model.editing?.computer == "pc01.example.com" && model.alert == nil && !model.isImportingRDP)
        // A second file would replace what the editor holds.
        model.openRDPFile(notLocalNamed: "other.rdp")
        #expect(model.editing?.computer == "pc01.example.com" && model.alert == .rdpWhileEditing)
        // Import's file dialog (Linux) closes after that: the editor is kept too.
        model.alert = nil
        model.importRDP(from: directory.appending(path: "other.rdp"))
        #expect(model.editing?.computer == "pc01.example.com" && model.alert == .rdpWhileEditing)
        // An alert that waits is not replaced.
        model.alert = .profilesNotSaved
        model.open(rdpFile: file)
        #expect(model.alert == .profilesNotSaved)
        model.editing = nil
        model.alert = nil
        model.openRDPFile(notLocalNamed: "other.rdp")
        #expect(model.alert == .rdpUnreadable)
    }

    @Test(.usesPreferences) func doesNotConnectWithoutAGateway() throws {
        defer { cleanUp() }
        let model = model()
        // Saved by an older version, which allowed connecting without a gateway.
        model.save(ConnectionProfile(name: "Old", computer: try HostAddress(parsing: "pc01.example.com")))
        #expect(!model.isReadyToConnect)
        model.connect()
        #expect(model.alert == .gatewayMissing && !model.session.isRunning)
    }

    @Test(.usesPreferences) func aNetworkChangeLooksForTheCardsRootAgain() throws {
        defer { cleanUp() }
        let model = model()
        let report = try #require(recorder.network)
        model.pkinitLookupFailed = ["aa"]
        report("satisfied en0")  // the first report at launch only records the network
        #expect(model.pkinitLookupFailed == ["aa"])
        report("satisfied en0")
        #expect(model.pkinitLookupFailed == ["aa"])
        report("satisfied en0,utun3")
        #expect(model.pkinitLookupFailed.isEmpty)
    }

    @Test(.usesPreferences) func checksTheGatewayOfTheSelectedConnection() async throws {
        defer { cleanUp() }
        let model = model(gatewayAnswers: .unreachable)
        let gateway = try HostAddress(parsing: "rdg.example.com")
        let computer = try HostAddress(parsing: "pc01.example.com")
        model.save(ConnectionProfile(name: "Office", computer: computer, gateway: gateway))
        var waited = 0
        while model.gatewayStatus == nil, waited < 200 {
            try await Task.sleep(for: .milliseconds(10))
            waited += 1
        }
        #expect(model.gatewayStatus == .unreachable && recorder.probed == [gateway])
    }

    @Test(.usesPreferences) func theSupportPageOpensInTheBrowser() {
        defer { cleanUp() }
        let model = model()
        model.finishDonationOffer(openingPage: true)
        #expect(recorder.opened == [ProjectLinks.donation] && !model.showsDonationOffer)
        // Never offered again: saved in the platform's preferences, not the user's.
        #expect(defaults.bool(forKey: DonationPrompt.finishedKey))
    }

    @Test(.usesPreferences) func tellsAboutANewerVersionUntilClosed() async throws {
        defer { cleanUp() }
        let model = model(newVersions: ("0.8.1", { "0.9.0\n" }))
        let profile = ConnectionProfile(
            name: "Office", computer: try HostAddress(parsing: "pc01.example.com"),
            gateway: try HostAddress(parsing: "rdg.example.com"))
        model.save(profile)
        var waited = 0
        while model.newVersion == nil, waited < 200 {
            try await Task.sleep(for: .milliseconds(10))
            waited += 1
        }
        #expect(model.newVersion == "0.9.0" && model.connectionDetail?.newVersion == "0.9.0")
        model.finishNewVersionNotice(openingPage: true)
        #expect(model.newVersion == nil && recorder.opened == [NewVersionCheck.releasePage])
        // A new start does not tell about the closed version again.
        #expect(self.model(newVersions: ("0.8.1", { nil })).newVersion == nil)
    }

    @Test(.usesPreferences) func turningTheCheckOnChecksAtOnce() async throws {
        defer { cleanUp() }
        defaults.set(false, forKey: NewVersionCheck.enabledKey)
        let model = model(newVersions: ("0.8.1", { "0.9.0" }))
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.newVersion == nil)  // off: no check
        defaults.set(true, forKey: NewVersionCheck.enabledKey)
        model.newVersionSettingChanged()
        var waited = 0
        while model.newVersion == nil, waited < 200 {
            try await Task.sleep(for: .milliseconds(10))
            waited += 1
        }
        #expect(model.newVersion == "0.9.0")
        defaults.set(false, forKey: NewVersionCheck.enabledKey)
        model.newVersionSettingChanged()
        #expect(model.newVersion == nil)  // off: the notice goes at once
    }

    @Test(.usesPreferences) func macNeverChecksForVersions() {
        defer { cleanUp() }
        #expect(model().newVersion == nil)
        #expect(defaults.object(forKey: NewVersionCheck.lastCheckKey) == nil)
    }
}
