import Foundation
import Testing

@testable import DistantoKit

struct LineSplitterTests {
    @Test func splitsAtEveryLineEnd() {
        var splitter = LineSplitter()
        #expect(splitter.append(Array("one\ntwo\r".utf8)) == ["one", "two"])
        // `\r\n` split between two reads is one line end.
        #expect(splitter.append(Array("\nthree\rfour".utf8)) == ["three"])
        #expect(splitter.append(Array("\n\n".utf8)) == ["four", ""])
        #expect(splitter.finish() == nil)
        #expect(splitter.append([0x6F, 0x6B, 0xFF]) == [])
        #expect(splitter.finish() == "ok\u{FFFD}")
    }
}

struct LogLineTests {
    @Test func leavesOutPrivateValues() {
        let host = "pc01.example.com"
        let line: LogLine = "Gateway \(hashed: host) for \(private: "Jan Novák"): \(3) tries"
        let rendered = line.rendered(salt: "s")
        #expect(!rendered.contains(host) && !rendered.contains("Jan"))
        #expect(rendered.hasPrefix("Gateway <hash: ") && rendered.hasSuffix(" for <private>: 3 tries"))
        // The same value gives the same hash within a run, another value another one.
        #expect(rendered == line.rendered(salt: "s"))
        let other: LogLine = "Gateway \(hashed: "pc02.example.com") for \(private: "x"): \(3) tries"
        #expect(other.rendered(salt: "s") != rendered)
        #expect(line.rendered(salt: "t") != rendered)
    }
}

/// The session with a script in place of the RDP client.
@MainActor
struct SessionControllerTests {
    final class Recorder {
        var sleepPrevented = 0
        var sleepAllowed = 0
        var closedDialogs: [String] = []
        var ends: [SessionEnd] = []
        var pinDialogs: PINDialogObserver?
    }

    let directory: URL
    let recorder = Recorder()

    init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "session-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func session() -> SessionController {
        let recorder = recorder
        let platform = SessionPlatform(
            preventSleep: {
                recorder.sleepPrevented += 1
                return { recorder.sleepAllowed += 1 }
            },
            observePINDialogs: { recorder.pinDialogs = $0 },
            closePINDialog: { recorder.closedDialogs.append($0) }, logger: .none,
            logFiles: SessionLogFiles(directory: directory.appending(path: "logs")))
        let session = SessionController(platform: platform)
        session.onEnded = { recorder.ends.append($0) }
        return session
    }

    func client(_ script: String) throws -> FreeRDPCommand {
        let url = directory.appending(path: "client.sh")
        try writeScript(script, to: url)
        let profile = ConnectionProfile(
            name: "Office", computer: try HostAddress(parsing: "pc01.example.com"),
            gateway: try HostAddress(parsing: "rdg.example.com"))
        var command = try FreeRDPCommand(
            executable: url, profile: profile, pkcs11Module: "/usr/lib/pkcs11.so",
            config: FreeRDPClientConfig(directory: directory))
        command.arguments = ["/v:pc01.example.com"]
        command.environment = [:]
        return command
    }

    func waitUntilEnded(_ session: SessionController) async {
        for _ in 0..<200 where session.isRunning {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    @Test func readsTheClientOutputToTheEnd() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = session()
        let command = try client("echo 'first line'\nprintf 'last line without an end'\n")
        session.connect(command, gateway: nil, preventSleep: true)
        #expect(session.isRunning && session.phase == .starting)
        await waitUntilEnded(session)
        #expect(!session.isRunning)
        #expect(session.log.lines.map(\.text).suffix(2) == ["first line", "last line without an end"])
        #expect(recorder.ends.count == 1 && recorder.sleepPrevented == 1)
        #expect(recorder.sleepAllowed == 1)
        let file = try String(contentsOf: try #require(session.logFileURL), encoding: .utf8)
        #expect(file.hasPrefix("Distanto: /v:pc01.example.com\n") && file.contains("first line\n"))
    }

    @Test func stopEndsTheClient() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = session()
        session.connect(try client("echo started\nexec sleep 30\n"), gateway: nil)
        for _ in 0..<200 where session.log.lines.isEmpty {
            try? await Task.sleep(for: .milliseconds(25))
        }
        session.stop()
        #expect(session.isStopping)
        await waitUntilEnded(session)
        #expect(!session.isRunning && !session.isStopping)
        #expect(recorder.ends == [.closedByUser] && recorder.sleepPrevented == 0)
    }

    @Test func followsOnlyItsOwnPINDialog() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = session()
        // The client passes the session ID on to the PIN dialog it starts.
        session.connect(try client("echo \"$\(PINDialogMessages.sessionVariable)\"\nexec sleep 30\n"), gateway: nil)
        for _ in 0..<200 where session.log.lines.isEmpty {
            try? await Task.sleep(for: .milliseconds(25))
        }
        let own = try #require(session.log.lines.first?.text)
        #expect(UUID(uuidString: own) != nil)
        // What the platform reports reaches the session (observed once it was made).
        let report = try #require(recorder.pinDialogs)
        report(.shown, "another session")
        report(.shown, nil)
        #expect(session.phase == .starting)
        report(.shown, own)
        #expect(session.phase == .waitingForPIN)
        session.stop()
        #expect(recorder.closedDialogs == [own])
        await waitUntilEnded(session)
    }

    @Test func takingTheCardOutClosesThePINDialog() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = session()
        // As FreeRDP when its PIN dialog closes without a PIN: the attempt fails.
        let closed = directory.appending(path: "closed").path
        var command = try client(
            "echo \"$\(PINDialogMessages.sessionVariable)\"\nwhile [ ! -f '\(closed)' ]; do sleep 0.05; done\n"
                + "echo 'ERROR: freerdp_connect failed'\nexit 1\n")
        command.arguments.append("/smartcard:Reader A")
        session.connect(command, gateway: nil)
        for _ in 0..<200 where session.log.lines.isEmpty {
            try? await Task.sleep(for: .milliseconds(25))
        }
        let own = try #require(session.log.lines.first?.text)
        let report = try #require(recorder.pinDialogs)
        // Before the dialog, another reader, a card put in: nothing closes.
        session.cardInReader("Reader A 01", present: false)
        report(.shown, own)
        session.cardInReader("Reader B 01", present: false)
        session.cardInReader("Reader A 01", present: true)
        #expect(recorder.closedDialogs.isEmpty && session.phase == .waitingForPIN)
        session.cardInReader("Reader A 01", present: false)
        #expect(recorder.closedDialogs == [own])
        // Once, however many readers or slots report it.
        session.cardInReader("Reader A 01", present: false)
        #expect(recorder.closedDialogs == [own])
        // Closing the dialog reports a cancelled dialog: the end still says why.
        report(.cancelled, own)
        #expect(FileManager.default.createFile(atPath: closed, contents: nil))
        await waitUntilEnded(session)
        #expect(recorder.ends == [.failed(.cardTakenOut)])
    }

    @Test func aPINSentBeforeTheCardWentOutIsNotUndone() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = session()
        let done = directory.appending(path: "done").path
        var command = try client(
            "echo \"$\(PINDialogMessages.sessionVariable)\"\nwhile [ ! -f '\(done)' ]; do sleep 0.05; done\n"
                + "echo 'ERROR: freerdp_connect failed'\nexit 1\n")
        command.arguments.append("/smartcard:Reader A")
        session.connect(command, gateway: nil)
        for _ in 0..<200 where session.log.lines.isEmpty {
            try? await Task.sleep(for: .milliseconds(25))
        }
        let own = try #require(session.log.lines.first?.text)
        let report = try #require(recorder.pinDialogs)
        report(.shown, own)
        report(.submitted, own)
        // After the PIN went: the dialog is gone, the failure is the client's own.
        session.cardInReader("Reader A 01", present: false)
        #expect(recorder.closedDialogs.isEmpty)
        #expect(FileManager.default.createFile(atPath: done, contents: nil))
        await waitUntilEnded(session)
        #expect(recorder.ends.count == 1 && recorder.ends != [.failed(.cardTakenOut)])
    }
}
