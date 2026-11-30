import Foundation
import Testing

@testable import DistantoKit

/// What Copy Log and the saved archive hold (both apps).
struct LogWindowExportTests {
    @Test func importantMessagesOnePerLineWithTheirMark() {
        let entries: [ConnectionLog.Entry] = [
            .init(id: 0, time: "16:38:20", event: .connecting),
            .init(id: 1, time: "16:38:29", event: .connectionInterrupted),
            .init(id: 2, time: "16:38:30", event: .unknown("[ERROR][com.freerdp.core] failed", isError: true)),
        ]
        let text = LogWindow.importantText(entries) { $0 == .connecting ? "Connecting…" : "Interrupted" }
        #expect(
            text == "16:38:20  Connecting…\n16:38:29  ⚠ Interrupted\n16:38:30  ✖ [ERROR][com.freerdp.core] failed\n")
    }

    /// The whole log comes from its file (with the command line); without one, from the lines kept.
    @Test func theWholeLogComesFromItsFile() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "log-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("Distanto: /v:pc01.example.com\nfirst\n".utf8).write(to: file)
        #expect(
            await LogWindow.wholeLog(file: file, lines: ["first"])
                == Data("Distanto: /v:pc01.example.com\nfirst\n".utf8))
        #expect(await LogWindow.wholeLog(file: nil, lines: ["a", "b"]) == Data("a\nb".utf8))
    }
}

extension LogWindowExportTests {
    /// The saved archive holds no name of the computer, the gateway or the account.
    @Test func theSavedArchiveIsAnonymous() throws {
        let target = FileManager.default.temporaryDirectory.appending(path: "log-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: target) }
        let log = Data("Distanto: /v:pc01.example.com /g:rdg.example.com\nconnected to pc01.example.com\n".utf8)
        try LogArchive.save(
            to: target, folder: "Distanto-log",
            .init(log: log, important: "10:00:00  Connecting to pc01.example.com\n", diagnostics: "Version 1\n"),
            anonymizer: LogAnonymizer(computer: "pc01.example.com", gateway: "rdg.example.com", name: "Office"))
        let files = try ZipArchiveTests.files(in: try Data(contentsOf: target))
        let saved = try #require(files["Distanto-log/connection.log"])
        let important = try #require(files["Distanto-log/important.txt"])
        #expect(!saved.isEmpty && !saved.contains("example.com") && !important.contains("pc01"))
        #expect(files["Distanto-log/diagnostics.txt"] == "Version 1\n")
    }
}
