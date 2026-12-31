import DistantoKit
import Foundation
import Testing

struct SessionLogFilesTests {
    func withDirectory(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "distanto-logs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    func content(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    @Test func keepsTheLastFewLogs() throws {
        try withDirectory { directory in
            let logs = SessionLogFiles(directory: directory, keep: 3)
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            for run in 1...5 {
                // The last two start within the same second.
                let (_, handle) = try logs.startNew(at: start + Double(min(run, 4)))
                handle.write(Data("run \(run)".utf8))
                try handle.close()
            }
            #expect(try logs.all().map(content) == ["run 5", "run 4", "run 3"])
            #expect(logs.latest.lastPathComponent == "last-session.log")
            #expect(try content(logs.latest) == "run 5")
        }
    }

    /// The local time in the names went back (another time zone): the new log stays.
    @Test func theClockGoingBackKeepsTheNewLog() throws {
        try withDirectory { directory in
            let logs = SessionLogFiles(directory: directory, keep: 2)
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            for run in 1...4 {
                let (url, handle) = try logs.startNew(at: start - Double(run) * 3600)
                handle.write(Data("run \(run)".utf8))
                try handle.close()
                #expect(try content(url) == "run \(run)" && content(logs.latest) == "run \(run)")
                // Not left to the resolution of the file system's times.
                try FileManager.default.setAttributes(
                    [.modificationDate: start + Double(run)], ofItemAtPath: url.path(percentEncoded: false))
            }
            #expect(try logs.all().map(content) == ["run 4", "run 3"])
        }
    }

    @Test func aRunningConnectionKeepsItsLog() throws {
        try withDirectory { directory in
            let logs = SessionLogFiles(directory: directory, keep: 2)
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            let running = try logs.startNew(at: start)
            for run in 1...4 {
                try logs.startNew(at: start + Double(run), inUse: [running.url]).handle.close()
            }
            running.handle.write(Data("still running".utf8))
            #expect(try content(running.url) == "still running")
            #expect(logs.all().count == 3)
        }
    }

    @Test func keepsTheLogsOfAnOlderVersion() throws {
        try withDirectory { directory in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for (index, name) in ["last-session.log", "last-session.1.log"].enumerated() {
                let file = directory.appending(path: name)
                try Data("old \(index)".utf8).write(to: file)
                try FileManager.default.setAttributes(
                    [.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 - Double(index) * 60)],
                    ofItemAtPath: file.path(percentEncoded: false))
            }
            let logs = SessionLogFiles(directory: directory)
            try logs.startNew().handle.close()
            #expect(try logs.all().map(content) == ["", "old 0", "old 1"])
            #expect(try content(logs.latest).isEmpty)
        }
    }

    @Test func nameOfASavedLog() throws {
        let date = try #require(
            Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 16, minute: 5)))
        #expect(SessionLogFiles.exportName(at: date) == "Distanto-log-2026-11-26-1605.log")
    }
}
