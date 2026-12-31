import Foundation
import Testing

@testable import DistantoKit

struct DesktopSwitcherTests {
    let office = UUID()
    let archive = UUID()

    @Test func tellsAClientTheDesktops() {
        let desktops = [
            DesktopSwitcher.Desktop(id: office, name: "Kancelář 2", isReconnecting: false, processID: 41),
            DesktopSwitcher.Desktop(id: archive, name: "Archiv\nend", isReconnecting: true, processID: 42),
        ]
        #expect(
            DesktopSwitcher.message(desktops, own: office) == """
                desktops
                desktop \(office) own 41 Kancelář 2
                desktop \(archive) reconnecting 42 Archiv end
                end

                """)
        #expect(DesktopSwitcher.message(desktops, own: archive).contains("\(office) other 41"))
    }

    @Test func readsWhatTheUserClicked() {
        let prefix = "[10:00:00:000] [1:2] [INFO][com.freerdp.client.sdl] - [sdl_run]: "
        #expect(
            DesktopSwitcher.request(in: prefix + "the user asked to show the desktop \(archive)")
                == .desktop(archive, token: ""))
        #expect(
            DesktopSwitcher.request(in: prefix + "the user asked to show the desktop \(archive) (token a-1_TIME0)\n")
                == .desktop(archive, token: "a-1_TIME0"))
        #expect(
            DesktopSwitcher.request(in: prefix + "the user asked to show the main window (token x_TIME12)")
                == .mainWindow(token: "x_TIME12"))
        #expect(
            DesktopSwitcher.request(in: prefix + "the user asked to show the main window") == .mainWindow(token: ""))
        // Quoted elsewhere, cut or with a token that could be more than one word.
        for line in [
            "the user asked to show the main window", prefix + "the user asked to show the desktop",
            prefix + "the user asked to show the desktop nonsense",
            prefix + "the user asked to show the main window (token a b)",
            prefix + "the user asked to show the connection log",
        ] {
            #expect(DesktopSwitcher.request(in: line) == nil, "\(line)")
        }
    }
}

struct SameComputerTests {
    @Test func comparesTheComputerAndTheGateway() throws {
        func profile(_ computer: String, _ gateway: String) throws -> ConnectionProfile {
            ConnectionProfile(
                name: UUID().uuidString, computer: try HostAddress(parsing: computer),
                gateway: try HostAddress(parsing: gateway))
        }
        let office = try profile("pc01.example.com", "rdg.example.com")
        #expect(office.isSameComputer(as: try profile("PC01.example.com:3389", "rdg.example.com:443")))
        #expect(!office.isSameComputer(as: try profile("pc01.example.com:3390", "rdg.example.com")))
        #expect(!office.isSameComputer(as: try profile("pc02.example.com", "rdg.example.com")))
        #expect(!office.isSameComputer(as: try profile("pc01.example.com", "other.example.com")))
    }
}

/// Several connections with scripts in place of the RDP client.
extension AppModelTests {
    private func add(_ name: String, to model: AppModel) throws -> ConnectionProfile {
        let profile = ConnectionProfile(name: name, computer: try HostAddress(parsing: "\(name).example.com"))
        model.save(profile)
        return profile
    }

    /// The client writes what a client with a desktop does once the file `<name>.go` is there, and
    /// copies its input to `<name>.input`. Nothing it started outlives it: on Linux `Process` ends
    /// only with the last process that has its descriptors, and in the tests the signals but KILL are
    /// blocked in what the script starts.
    private func prepared(_ profile: ConnectionProfile) throws -> ConnectionSession.Prepared {
        let url = directory.appending(path: "\(profile.name).sh")
        let base = directory.appending(path: profile.name).path(percentEncoded: false)
        try writeScript(
            """
            exec 3<&0
            cat <&3 > '\(base).input' &
            reader=$!
            trap 'kill -KILL $reader; exit 0' TERM
            echo started
            while [ ! -e '\(base).go' ]; do sleep 0.02; done
            echo '[INFO][com.freerdp.gdi] - [gdi_init_ex]: Local framebuffer format PIXEL_FORMAT_BGRA32'
            while [ ! -e '\(base).end' ]; do sleep 0.02; done
            kill -KILL $reader

            """, to: url)
        var gateway = profile
        gateway.gateway = try HostAddress(parsing: "rdg.example.com")
        var command = try FreeRDPCommand(
            executable: url, profile: gateway, pkcs11Module: "/usr/lib/pkcs11.so",
            config: FreeRDPClientConfig(directory: directory))
        command.arguments = []
        command.environment = [:]
        // No gateway: nothing is checked before the client starts.
        return .init(command: command, profile: profile, security: .rdpOnly, preventSleep: false)
    }

    private func start(_ session: ConnectionSession, _ profile: ConnectionProfile, in model: AppModel) throws {
        let prepared = try prepared(profile)
        model.start(session, profile) { .ready(prepared) }
    }

    private func signal(_ profile: ConnectionProfile, _ what: String) throws {
        try Data().write(to: directory.appending(path: "\(profile.name).\(what)"))
    }

    private func wait(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<400 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test(.usesPreferences) func connectionsSignInOneAfterAnother() async throws {
        defer { cleanUp() }
        let model = model()
        let (office, archive) = (try add("office", to: model), try add("archive", to: model))
        let (first, second) = (model.makeSession(for: office.id), model.makeSession(for: archive.id))
        var shown: [UUID] = []
        var ended: [UUID] = []
        model.onDesktopShown = { shown.append($0) }
        model.onClientEnded = { id, _ in ended.append(id) }
        var opened: [UUID] = []
        model.onOpenDesktop = { opened.append($0) }

        try start(first, office, in: model)
        try start(second, archive, in: model)
        #expect(first.isSigningIn && second.isWaiting && model.rowStatus(of: archive.id) == .waiting)
        #expect(model.selectedProfile == archive && model.sessionButton == .cancel && model.isBusy)
        #expect(model.connectionDetail?.session == .waiting(for: "office"))

        try signal(office, "go")
        #expect(await wait { second.controller.isRunning })
        // Windows of the first one reads the card now: the second one still waits for the user.
        #expect(model.rowStatus(of: archive.id) == .waiting && model.sessionButton == .cancel)
        #expect(model.connectionDetail?.session == .waiting(for: "office"))
        #expect(shown == [office.id] && first.hasDesktop && model.rowStatus(of: office.id) == .connected)
        try signal(archive, "go")
        #expect(await wait { model.desktops.count == 2 })
        #expect(model.rowStatus(of: archive.id) == .connected && model.queuedBehind(second) == nil)
        // Both clients know both desktops, each its own one.
        for (own, other) in [(office, archive), (archive, office)] {
            let input = directory.appending(path: "\(own.name).input")
            let told = await wait {
                let text = (try? String(contentsOf: input, encoding: .utf8)) ?? ""
                return text.contains("desktop \(own.id) own") && text.contains("desktop \(other.id) other")
            }
            #expect(told, "\(own.name)")
        }
        // A double click in the list shows the desktop of a running connection.
        model.open(office.id)
        #expect(opened == [office.id] && model.selectedProfile == office && model.selectedDesktop == office.id)
        // Each has its own log.
        #expect(first.controller.logFileURL != second.controller.logFileURL)

        try signal(office, "end")
        #expect(await wait { !first.controller.isRunning })
        #expect(ended == [office.id] && second.hasDesktop && model.desktops.map(\.id) == [archive.id])
        model.stopAll()
        #expect(await wait { model.activeSessions.isEmpty })
    }

    @Test(.usesPreferences) func aWaitingConnectionCanBeCancelled() async throws {
        defer { cleanUp() }
        let model = model()
        let (office, archive) = (try add("office", to: model), try add("archive", to: model))
        let (first, second) = (model.makeSession(for: office.id), model.makeSession(for: archive.id))
        try start(first, office, in: model)
        try start(second, archive, in: model)
        model.stopSelected()
        #expect(!second.isActive && first.isActive && model.sessionButton == .connect)
        // The next one also starts when the first one ends without a desktop.
        try start(second, archive, in: model)
        #expect(second.isWaiting)
        first.stop()
        #expect(await wait { second.controller.isRunning })
        #expect(!first.controller.isRunning)
        model.stopAll()
        #expect(await wait { model.activeSessions.isEmpty })
    }

    /// A connection cancelled or deleted while it waits does not hold up those after it.
    @Test(.usesPreferences) func aDeletedConnectionLeavesTheQueue() async throws {
        defer { cleanUp() }
        let model = model()
        let (office, archive) = (try add("office", to: model), try add("archive", to: model))
        let third = try add("third", to: model)
        try start(model.makeSession(for: office.id), office, in: model)
        #expect(await wait { model.session(of: office.id)?.controller.isRunning == true })
        try start(model.makeSession(for: archive.id), archive, in: model)
        model.session(of: archive.id)?.stop()
        model.delete(archive)
        #expect(model.queue.isEmpty && model.session(of: archive.id) == nil)
        try start(model.makeSession(for: third.id), third, in: model)
        try signal(office, "go")
        #expect(await wait { model.session(of: third.id)?.controller.isRunning == true })
        model.stopAll()
        #expect(await wait { model.activeSessions.isEmpty })
    }

    /// Quitting while a connection is prepared: its client never starts, nor any other.
    @Test(.usesPreferences) func nothingStartsWhileQuitting() async throws {
        defer { cleanUp() }
        let model = model()
        let (office, archive) = (try add("office", to: model), try add("archive", to: model))
        let first = model.makeSession(for: office.id)
        let ready = try prepared(office)
        var (asked, answered) = (false, false)
        model.start(first, office) {
            asked = true
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            answered = true
            return .ready(ready)
        }
        #expect(first.isSigningIn && model.isPreparingConnection == (model.selectedProfile == office))
        #expect(await wait { asked })
        model.stopAll()
        #expect(!first.isActive && model.activeSessions.isEmpty)
        #expect(await wait { answered })
        try start(model.makeSession(for: archive.id), archive, in: model)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.activeSessions.isEmpty && first.lastAttempt == nil)
    }

    /// The card is read when the connection's turn comes: one taken out meanwhile starts no client.
    @Test(.usesPreferences) func aWaitingConnectionUsesTheCardOfItsTurn() async throws {
        defer { cleanUp() }
        let model = model()
        let (office, archive) = (try add("office", to: model), try add("archive", to: model))
        let (first, second) = (model.makeSession(for: office.id), model.makeSession(for: archive.id))
        try start(first, office, in: model)
        #expect(await wait { first.controller.isRunning })
        var asked = false
        model.start(second, archive) {
            asked = true
            return .noCard
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(!asked && second.isWaiting)
        first.stop()
        #expect(await wait { second.controller.phase == .ended(.failed(.noCertificate)) })
        #expect(asked && !second.isActive && model.rowStatus(of: archive.id) == .failed)
        // One that did not wait: the window already shows there is no card.
        model.start(first, office) { .noCard }
        #expect(await wait { !first.isActive })
        #expect(first.controller.phase == .ended(.closedByUser))
    }

    /// One that cannot start after waiting: the window comes back and shows why.
    @Test(.usesPreferences) func aRefusedConnectionShowsTheWindow() async throws {
        defer { cleanUp() }
        let model = model()
        let (office, archive) = (try add("office", to: model), try add("archive", to: model))
        let (first, second) = (model.makeSession(for: office.id), model.makeSession(for: archive.id))
        var shown = 0
        model.onShowMainWindow = { _ in shown += 1 }
        model.start(second, archive) { .refused }  // the user is there
        #expect(await wait { !second.isActive })
        #expect(shown == 0)
        try start(first, office, in: model)
        #expect(await wait { first.controller.isRunning })
        model.start(second, archive) { .refused }
        model.select(office.id)
        try signal(office, "go")
        #expect(await wait { shown == 1 })
        #expect(model.selectedProfile == archive && !second.isActive && first.hasDesktop)
        model.stopAll()
        #expect(await wait { model.activeSessions.isEmpty })
    }

    /// Behind another desktop the window may be hidden: a connection that did not wait says it too.
    @Test(.usesPreferences) func aFailedStartBehindADesktopShows() async throws {
        defer { cleanUp() }
        let model = model()
        let (office, archive) = (try add("office", to: model), try add("archive", to: model))
        let (first, second) = (model.makeSession(for: office.id), model.makeSession(for: archive.id))
        var shown = 0
        model.onShowMainWindow = { _ in shown += 1 }
        try start(first, office, in: model)
        try signal(office, "go")
        #expect(await wait { first.hasDesktop })
        model.start(second, archive) { .refused }
        #expect(await wait { shown == 1 } && model.selectedProfile?.id == archive.id)
        model.start(second, archive) { .noCard }
        #expect(await wait { second.controller.phase == .ended(.failed(.noCertificate)) })
        model.stopAll()
        #expect(await wait { model.activeSessions.isEmpty })
    }

    /// Started once the other desktop was open: it waits only when that one's Windows works with the card.
    @Test(.usesPreferences) func aStartingConnectionWaitsForADesktopUsingTheCard() async throws {
        defer { cleanUp() }
        let model = model()
        let (office, archive) = (try add("office", to: model), try add("archive", to: model))
        let (first, second) = (model.makeSession(for: office.id), model.makeSession(for: archive.id))
        try start(first, office, in: model)
        try signal(office, "go")
        #expect(await wait { first.hasDesktop })
        try start(second, archive, in: model)
        #expect(await wait { second.controller.isRunning })
        #expect(model.queuedBehind(second) == nil && model.rowStatus(of: archive.id) == .connecting)
        first.controller.onCardUsed?()
        #expect(model.queuedBehind(second) == "office" && model.queuedBehind(first) == nil)
        first.stop()
        #expect(await wait { !first.controller.isRunning })
        #expect(model.queuedBehind(second) == nil && model.rowStatus(of: archive.id) == .connecting)
        model.stopAll()
        #expect(await wait { model.activeSessions.isEmpty })
    }

    /// The cards are read through the module of the connection being prepared, not of the selected one,
    /// and only through one that may be loaded.
    @Test(.usesPreferences) func aConnectionIsPreparedWithItsOwnModule() async throws {
        defer { cleanUp() }
        // Files nobody signed: each has to be approved.
        let paths = ["a.dylib", "b.dylib"].map { directory.appending(path: $0) }
        for (index, path) in paths.enumerated() { try Data("module \(index)".utf8).write(to: path) }
        let modules = paths.map { $0.path(percentEncoded: false) }
        let model = model(
            modules: modules.map { .init(name: URL(filePath: $0).lastPathComponent, modulePath: $0) })
        var office = try add("office", to: model)
        var archive = try add("archive", to: model)
        (office.pkcs11Module, archive.pkcs11Module) = (modules[0], modules[1])
        for profile in [office, archive] {
            model.save(profile)
            guard case .needsApproval(let path, let sha256) = model.moduleProblem else {
                Issue.record("\(String(describing: model.moduleProblem))")
                return
            }
            model.approveModule(path: path, sha256: sha256)
        }
        #expect(model.selectedProfile == archive && model.cards.module == modules[1])
        let session = model.makeSession(for: office.id)
        var used: [String?] = []
        model.start(session, office) {
            model.refreshMiddleware()
            used.append(model.cards.module)
            model.select(office.id)
            model.select(archive.id)
            used.append(model.cards.module)
            return .refused
        }
        #expect(await wait { !session.isActive })
        #expect(used == [modules[0], modules[0]] && model.cards.module == modules[1])
        // Changed after it was approved.
        try Data("something else".utf8).write(to: paths[0])
        #expect(model.evaluateModule(of: office).module == nil)
        #expect(model.evaluateModule(of: archive).module == modules[1])
    }

    @Test(.usesPreferences) func oneComputerIsUsedByOneConnection() throws {
        defer { cleanUp() }
        let model = model()
        let office = try add("office", to: model)
        var again = office
        again = ConnectionProfile(name: "again", computer: office.computer)
        model.save(again)
        #expect(model.sameComputer(as: again) == nil)
        model.makeSession(for: office.id).preparing = office
        #expect(model.sameComputer(as: again)?.id == office.id)
        #expect(model.connectionDetail?.sameComputer == "office" && !model.isReadyToConnect)
        #expect(model.sameComputer(as: office) == nil && model.selectedDesktop == nil)
    }
}

/// What happens to a failure's page while other connections run.
extension AppModelTests {
    private func add(_ name: String, gateway: String, to model: AppModel) throws -> ConnectionProfile {
        let profile = ConnectionProfile(
            name: name, computer: try HostAddress(parsing: "pc01.example.com"),
            gateway: try HostAddress(parsing: gateway))
        model.save(profile)
        return profile
    }

    private func settled(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        return condition()
    }

    /// Another connection uses the computer: the buttons of the failure do nothing, also not to the
    /// remembered security.
    @Test(.usesPreferences) func aFailedConnectionWaitsForItsComputer() throws {
        defer { cleanUp() }
        let model = model()
        let other = try add("other", gateway: "rdg.example.com", to: model)
        let office = try add("office", gateway: "rdg.example.com", to: model)
        let session = model.makeSession(for: office.id)
        let remembered = RememberedSecurity(method: .tls, date: Date())
        model.securityMemory.remember(remembered, for: office)
        session.lastAttempt = (office, SecurityPlan(arguments: [], floor: .tls))
        session.controller.fail(.computerOffersOnlyWeakerSecurity, "test")
        #expect(model.securityWeakened && model.canConnectAgain)
        model.makeSession(for: other.id).preparing = other
        #expect(!model.canConnectAgain)
        model.connectWithWeakerSecurity()
        #expect(model.securityMemory.remembered(for: office)?.method == .tls)
        #expect(model.securityWeakened && !session.isActive)
        // Free again, but nothing can be started (no card software): it stays as it was too.
        model.makeSession(for: other.id).preparing = nil
        model.connectWithWeakerSecurity()
        #expect(model.securityMemory.remembered(for: office)?.method == .tls)
    }

    /// The port answers while HTTPS fails: only a change of the network makes the failure outdated.
    @Test(.usesPreferences) func selectingAFailedConnectionKeepsItsError() async throws {
        defer { cleanUp() }
        let model = model(gatewayAnswers: .reachable)
        let failed = try add("failed", gateway: "rdg.example.com", to: model)
        _ = try add("other", gateway: "other.example.com", to: model)
        let controller = model.makeSession(for: failed.id).controller
        controller.fail(.gatewayUnreachable, "test")
        #expect(await settled { model.gatewayStatus == .reachable })
        model.select(failed.id)
        #expect(await settled { model.gatewayStatus == .reachable })
        #expect(controller.phase == .ended(.failed(.gatewayUnreachable)))
        let report = try #require(recorder.network)
        report("satisfied en0")
        report("satisfied en1")
        #expect(await settled { controller.phase == nil })
    }

    /// The result of the gateway selected before does not stay with a connection that runs.
    @Test(.usesPreferences) func aRunningConnectionForgetsAnotherGatewaysResult() async throws {
        defer { cleanUp() }
        let model = model(gatewayAnswers: .unreachable)
        let office = try add("office", gateway: "rdg.example.com", to: model)
        let session = model.makeSession(for: office.id)
        let script = directory.appending(path: "client.sh")
        try writeScript("trap 'exit 0' TERM\necho started\nwhile :; do sleep 0.02; done\n", to: script)
        var command = try FreeRDPCommand(
            executable: script, profile: office, pkcs11Module: "/usr/lib/pkcs11.so",
            config: FreeRDPClientConfig(directory: directory))
        command.arguments = []
        command.environment = [:]
        session.controller.connect(command, gateway: nil, preventSleep: false)
        #expect(await settled { session.controller.isRunning })
        _ = try add("other", gateway: "other.example.com", to: model)
        #expect(await settled { model.gatewayStatus == .unreachable })
        model.select(office.id)
        #expect(session.controller.isRunning && model.gatewayStatus == nil)
        session.stop()
        #expect(await settled { !session.controller.isRunning } && model.shownGatewayStatus == nil)
    }
}

/// Texts and states of several connections.
struct SeveralConnectionsTests {
    private let prefix = "[11:42:01:000] [1:2] [INFO][com.freerdp.core.smartcardlogon] - [x]: "

    @Test func waitsForACardInUse() throws {
        let waiting = prefix + "the smart card in reader 'Reader 1' is used by another program, waiting"
        #expect(ConnectionLog.cardWait(in: waiting) == true)
        #expect(ConnectionLog.cardWait(in: prefix + "the smart card in reader 'Reader 1' is free") == false)
        #expect(ConnectionLog.cardWait(in: prefix + "no longer waiting for the smart card after 60000 ms") == false)
        #expect(ConnectionLog.cardWait(in: prefix + "something else") == nil)
        var log = ConnectionLog()
        #expect(log.consume(waiting) == .normal)
        #expect(log.entries.map(\.event) == [.cardInUse])
    }

    /// Only during the attempt: a desktop's own use of the card is no news.
    @Test func cardInUseIsShownDuringTheAttempt() throws {
        let profile = ConnectionProfile(name: "office", computer: try HostAddress(parsing: "pc01.example.com"))
        func shown(_ phase: SessionPhase, stopping: Bool = false) -> Bool {
            ConnectionDetailContent(
                profile: profile, phase: phase, running: true, stopping: stopping, isLastAttempt: true, gateway: nil,
                readiness: .noCard, donationOffer: false, cardInUse: true
            ).cardInUse
        }
        #expect(shown(.authenticatingGateway) && !shown(.connected) && !shown(.authenticatingGateway, stopping: true))
    }

    @Test func windowsNameTheirConnection() {
        #expect(LogWindow.windowTitle("Log", connection: "office") == "Log – office")
        #expect(LogWindow.windowTitle("Log", connection: nil) == "Log")
        // Above "Signing in to pc01.example.com.": only what that does not say.
        func dialog(_ name: String?, host: String? = "pc01.example.com") -> String? {
            var environment = [PINDialogMessages.computerVariable: "pc01.example.com:3390"]
            environment[PINDialogMessages.connectionVariable] = name
            return PINDialogMessages.connection(in: environment, host: host)
        }
        #expect(dialog("office") == "office" && dialog("office", host: nil) == "office")
        #expect(dialog("PC01.example.com") == nil && dialog("pc01.example.com:3390") == nil)
        #expect(dialog("pc01.example.com", host: nil) == "pc01.example.com")
        #expect(dialog(nil) == nil && dialog("") == nil)
    }
}
