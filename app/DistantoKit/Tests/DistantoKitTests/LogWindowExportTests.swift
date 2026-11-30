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
