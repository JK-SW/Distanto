#if DEBUG
    import Foundation

    /// What a smoke test run found (`result.json`, read by `scripts/smoke-test.sh`).
    public struct SmokeResult: Codable, Equatable, Sendable {
        public enum Outcome: String, Codable, Sendable {
            /// The remote desktop showed (with RDP security or TLS: Windows' sign-in screen).
            case connected
            case failed
            /// The card was not ready, or the attempt did not end in time.
            case notRun
            /// The card refused the stored PIN: it was deleted, and the run must stop.
            case pinRejected
        }

        public struct Step: Codable, Equatable, Sendable {
            public var phase: String
            /// Since Connect.
            public var seconds: Double
        }

        public var outcome: Outcome
        /// What went wrong, in the app's terms (`SessionEnd`, a card state).
        public var problem: String?
        public var steps: [Step] = []
        public var secondsToDesktop: Double?
        public var negotiatedSecurity: String?
        /// The connection as tested (after the overrides).
        public var security: String?
        public var displayMode: String?
        public var scale: Int?
        /// The script took the screenshot (it wrote `captured` in time).
        public var captured = false
        /// The gateway accepted the sign-in with the card (the PIN was right): the connection went on to
        /// the computer. A PIN sent without this is not sent again (`scripts/smoke-run.sh` stops).
        public var pinAccepted = false
        /// The client asked for the PIN (any dialog: stored or typed by the user).
        public var pinRequested = false
        /// The card's sign-in certificate (SHA-1): the script deletes the stored PIN when the app could not.
        public var certificate: String?
        /// The stored PIN was sent and not accepted: it was deleted.
        public var storedPINDeleted = false
        /// The stored PIN was sent and not accepted, but the gateway accepted it earlier in this run (the
        /// attempt broke off): kept, the run stops all the same.
        public var storedPINKept = false
        /// Windows signed in (NLA: with the card): the client said so (`SmokeRunner.signedInMarker`);
        /// `nil` when not waited for (`SmokeTest.Spec.waitForSignInSeconds`).
        public var signedIn: Bool?
        public var secondsToSignIn: Double?
        /// The display chosen for full screen (`SmokeTest.Spec.fullScreenDisplayIndex`), as the settings name it.
        public var chosenDisplay: String?
        /// The displays the settings offered then.
        public var displays: [String]?
        /// From Disconnect until the client ended (`ClientStop` kills it after a grace period).
        public var secondsToQuit: Double?

        /// The exit status of the app: 0 connected, 1 failed, 2 not run, 3 PIN rejected.
        public var exitStatus: Int32 {
            switch outcome {
            case .connected: 0
            case .failed: 1
            case .notRun: 2
            case .pinRejected: 3
            }
        }
    }

    /// Runs the smoke test (`SmokeTest`) in the app: waits for the card, connects as Connect does,
    /// follows the session, lets the script take a screenshot of the desktop, disconnects and writes
    /// the result, then ends the app.
    @MainActor
    public final class SmokeRunner {
        private let test: SmokeTest
        private let model: AppModel
        /// The window of the client with this process ID, for the screenshot (macOS).
        private let windowID: (Int32) -> UInt32?
        /// The platform can find the client's window (macOS): wait for it before the screenshot.
        private let waitsForWindow: Bool
        /// Deletes the PIN stored for the certificate (SHA-1) after the card refused it.
        private let deleteStoredPIN: (String) -> Void
        private let quit: (Int32) -> Void
        private var result = SmokeResult(outcome: .notRun)
        /// The card's sign-in certificate (SHA-1) once it is ready: the stored PIN belongs to it.
        private var certificate: String?
        private static var running: SmokeRunner?

        public init(
            test: SmokeTest, model: AppModel, windowID: ((Int32) -> UInt32?)? = nil,
            deleteStoredPIN: @escaping (String) -> Void, quit: @escaping (Int32) -> Void
        ) {
            self.test = test
            self.model = model
            self.windowID = windowID ?? { _ in nil }
            waitsForWindow = windowID != nil
            self.deleteStoredPIN = deleteStoredPIN
            self.quit = quit
        }

        /// Starts the test asked for in the environment, once (Debug builds only).
        public static func startIfAsked(
            model: AppModel, windowID: ((Int32) -> UInt32?)? = nil,
            deleteStoredPIN: @escaping (String) -> Void, quit: @escaping (Int32) -> Void
        ) {
            guard running == nil, let test = SmokeTest.current() else { return }
            let runner = SmokeRunner(
                test: test, model: model, windowID: windowID, deleteStoredPIN: deleteStoredPIN, quit: quit)
            running = runner
            Task { await runner.run() }
        }

        public func run() async {
            let deadline = ContinuousClock.now + .seconds(test.spec.timeoutSeconds)
            if let profile = model.selectedProfile {
                result.security = profile.security.rawValue
                result.displayMode = profile.display.mode.rawValue
                result.scale = profile.display.validScale
            }
            guard let certificate = await readyCard(until: deadline) else { return finish() }
            self.certificate = certificate
            result.certificate = certificate  // not secret (the card shows it to anyone): the script needs it
            save()
            guard chooseDisplay() else { return finish() }
            let start = ContinuousClock.now
            var last: SessionPhase?
            model.connect()
            while ContinuousClock.now < deadline {
                if let alert = model.alert, !model.isBusy {
                    result.outcome = .failed
                    result.problem = "alert: \(alert)"
                    return finish()
                }
                let phase = model.session.phase
                if phase != last, let phase {
                    last = phase
                    result.steps.append(.init(phase: "\(phase)", seconds: seconds(since: start)))
                    if phase == .connectingComputer || phase.hasDesktop { result.pinAccepted = true }
                    if case .ended(let end) = phase { return ended(end) }
                    save()  // so far: an app that dies later (its desktop crashed) still tells what happened
                    // Also a desktop first seen while it reconnects (a short drop between two looks).
                    if phase.hasDesktop { return await connected(start: start) }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            result.outcome = .notRun
            result.problem = "timed out in \(last.map { "\($0)" } ?? "nothing")"
            model.session.stop()
            await waitForEnd(until: ContinuousClock.now + .seconds(30))
            finish()
        }

        /// The desktop shows: wait for the sign-in, take the screenshot, disconnect.
        private func connected(start: ContinuousClock.Instant) async {
            result.secondsToDesktop = seconds(since: start)
            result.outcome = .connected
            result.negotiatedSecurity = model.session.negotiatedSecurity?.rawValue
            save()
            await waitForSignIn(start: start)
            save()
            await capture()
            if case .ended(let end) = model.session.phase {
                // The session ended by itself while the test waited: not a working connection.
                result.outcome = .failed
                result.problem = "ended by itself after the desktop showed: \(end)"
                return finish()
            }
            save()
            let stopped = ContinuousClock.now
            model.session.stop()
            await waitForEnd(until: ContinuousClock.now + .seconds(30))
            result.secondsToQuit = seconds(since: stopped)
            finish()
        }

        /// Full screen on the display the spec names, chosen as in the connection's settings.
        private func chooseDisplay() -> Bool {
            guard let index = test.spec.fullScreenDisplayIndex else { return true }
            let displays = model.platform.displays()
            result.displays = displays.map(\.name)
            guard displays.indices.contains(index), var profile = model.selectedProfile else {
                result.problem = "no display \(index) of \(displays.count)"
                return false
            }
            profile.display.mode = .fullScreen
            profile.display.fullScreenDisplay = displays[index].choice
            model.save(profile)
            result.displayMode = profile.display.mode.rawValue
            result.chosenDisplay = displays[index].name
            return true
        }

        /// The card's sign-in certificate once the card is ready (the check of a new card finished).
        private func readyCard(until deadline: ContinuousClock.Instant) async -> String? {
            let wait = min(deadline, ContinuousClock.now + .seconds(90))
            while ContinuousClock.now < wait {
                if case .ready(let certificate, _, _) = model.cardReadiness, model.isReadyToConnect {
                    return certificate.sha1
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            result.problem = "card not ready: \(model.cardReadiness)"
            return nil
        }

        private func ended(_ end: SessionEnd) {
            result.outcome = .failed
            result.problem = "\(end)"
            // Why the PIN dialog did not answer, if it did not (never the PIN).
            let notes = (try? String(contentsOf: test.pinNotesURL, encoding: .utf8)) ?? ""
            if !notes.isEmpty {
                result.problem = "\(end); PIN: " + notes.split(separator: "\n").joined(separator: "; ")
            }
            if end == .failed(.wrongPIN) || end == .failed(.cardLocked) { result.outcome = .pinRejected }
            finish()
        }

        /// What happens to the stored PIN after an attempt.
        public enum StoredPINAction: Equatable, Sendable {
            case nothing, delete, keep
        }

        /// A PIN not sent, or accepted: nothing. Refused by the card (wrong, locked): deleted. Not accepted
        /// for another reason (the attempt broke off): kept only if the gateway accepted the same PIN
        /// earlier in this run – it is right – else deleted. The run stops either way (smoke-run.sh).
        nonisolated public static func storedPINAction(
            sent: Bool, accepted: Bool, refusedByCard: Bool, acceptedEarlier: Bool
        ) -> StoredPINAction {
            guard sent, !accepted else { return .nothing }
            return refusedByCard || !acceptedEarlier ? .delete : .keep
        }

        /// The stored PIN was sent but the gateway did not accept it: never sent again in this run, and
        /// deleted unless it is known to be right (CLAUDE: refused = deleted).
        private func forgetUnacceptedPIN() {
            if model.session.gatewayAccepted { result.pinAccepted = true }
            guard test.spec.storedPIN, let certificate else { return }
            let accepted = (try? String(contentsOf: test.acceptedPINsURL, encoding: .utf8)) ?? ""
            if result.pinAccepted {
                if !accepted.contains(certificate) {
                    try? Data((accepted + certificate + "\n").utf8).write(to: test.acceptedPINsURL, options: .atomic)
                }
                return
            }
            let notes = (try? String(contentsOf: test.pinNotesURL, encoding: .utf8)) ?? ""
            switch Self.storedPINAction(
                sent: notes.contains(SmokePIN.answeredNote), accepted: false,
                refusedByCard: result.outcome == .pinRejected, acceptedEarlier: accepted.contains(certificate))
            {
            case .nothing: break
            case .delete:
                deleteStoredPIN(certificate)
                result.storedPINDeleted = true
            case .keep: result.storedPINKept = true
            }
        }

        /// What the client logs once Windows signed in (patch 0014, at Save Session Info: logon); the
        /// integration test checks it through `ConnectionLog.logMarkers`.
        nonisolated public static let signedInMarker = "signed in: releasing the modifier keys"

        /// With NLA Windows signs in by itself after the desktop shows: the screenshot then shows it.
        private func waitForSignIn(start: ContinuousClock.Instant) async {
            guard test.spec.waitForSignInSeconds > 0 else { return }
            // Only NLA signs in to Windows by itself (TLS and RDP show its sign-in screen); unknown: waits.
            if let negotiated = model.session.negotiatedSecurity, negotiated != .nla { return }
            let wait = ContinuousClock.now + .seconds(test.spec.waitForSignInSeconds)
            while ContinuousClock.now < wait, model.session.isRunning {
                if model.session.log.texts.contains(where: { $0.contains(Self.signedInMarker) }) {
                    result.signedIn = true
                    result.secondsToSignIn = seconds(since: start)
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            result.signedIn = false
        }

        /// Lets the desktop draw, says so to the script and waits for its screenshot.
        private func capture() async {
            try? await Task.sleep(for: .seconds(test.spec.settleSeconds))
            let pid = model.session.clientProcessID
            var ready: [String: Any] = [:]
            if let pid {
                ready["clientPID"] = Int(pid)
                // The desktop window may show a few seconds after the connection (macOS; on Linux the
                // script waits for it).
                var window = windowID(pid)
                let wait = ContinuousClock.now + .seconds(60)
                while window == nil, waitsForWindow, ContinuousClock.now < wait {
                    try? await Task.sleep(for: .milliseconds(500))
                    window = windowID(pid)
                }
                if let window {
                    try? await Task.sleep(for: .seconds(3))  // let it draw
                    ready["windowID"] = Int(window)
                }
            }
            if let data = try? JSONSerialization.data(withJSONObject: ready) {
                try? data.write(to: test.readyURL)
            }
            let wait = ContinuousClock.now + .seconds(test.spec.captureSeconds)
            while ContinuousClock.now < wait {
                if FileManager.default.fileExists(atPath: test.capturedURL.path) {
                    result.captured = true
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }

        private func waitForEnd(until deadline: ContinuousClock.Instant) async {
            while model.session.isRunning, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(200))
            }
        }

        private func seconds(since start: ContinuousClock.Instant) -> Double {
            let elapsed = ContinuousClock.now - start
            let value = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            return (value * 10).rounded() / 10
        }

        private func save() {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(result) { try? data.write(to: test.resultURL, options: .atomic) }
        }

        private func finish() {
            result.pinRequested = model.session.pinRequested
            forgetUnacceptedPIN()
            save()
            // Nothing of the test stays on the machine (the script deletes its directory).
            if let defaults = UserDefaults(suiteName: SmokeTest.defaultsSuite) {
                defaults.removePersistentDomain(forName: SmokeTest.defaultsSuite)
                defaults.synchronize()
            }
            // What the automatic security remembered in the test (gateway and computer addresses).
            if let defaults = UserDefaults(suiteName: SecurityMemory.testSuite) {
                defaults.removePersistentDomain(forName: SecurityMemory.testSuite)
                defaults.synchronize()
            }
            quit(result.exitStatus)
        }
    }
#endif
