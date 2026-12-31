public import Foundation

/// Log files of the last few connections, kept for support (they never contain the PIN).
///
/// Each connection has a file of its own, named by the time it started
/// (`session-2026-12-31-104500.log`): several connections may be logged at once, so an older file
/// must not be renamed when another connection starts. `last-session.log` is a link to the newest.
public struct SessionLogFiles: Sendable {
    public let directory: URL
    public let keep: Int

    public init(directory: URL, keep: Int = 10) {
        self.directory = directory
        self.keep = max(keep, 1)
    }

    public static var standard: SessionLogFiles {
        SessionLogFiles(directory: AppDirectories.logs())
    }

    static let prefix = "session-"
    /// Before connections could run side by side: `last-session.log`, `last-session.1.log`, …
    static let formerPrefix = "last-session"

    /// Leads to the log of the connection started last.
    public var latest: URL { directory.appending(path: "last-session.log") }

    /// The name offered when the user saves the log: "Distanto-log-2026-11-26-1655.log".
    public static func exportName(at date: Date) -> String {
        "Distanto-log-\(formatted(date, "yyyy-MM-dd-HHmm")).log"
    }

    private static func formatted(_ date: Date, _ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    /// The logs, the newest first.
    public func all() -> [URL] {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        // By when they were written: the local time in the name may go back (another time zone). Then by
        // the name (without the extension: "…-001" is later).
        return files.filter { $0.lastPathComponent.hasPrefix(Self.prefix) && $0.pathExtension == "log" }
            .map { file in
                let written = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                return (file, written ?? .distantPast, file.deletingPathExtension().lastPathComponent)
            }
            .sorted { ($0.1, $0.2) > ($1.1, $1.2) }
            .map(\.0)
    }

    /// Creates an empty log and deletes the oldest ones over the limit.
    /// - Parameter inUse: the logs of connections that run or are shown; they are never deleted.
    public func startNew(at date: Date = Date(), inUse: Set<URL> = []) throws -> (url: URL, handle: FileHandle) {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        renameFormerLogs()
        let name = Self.prefix + Self.formatted(date, "yyyy-MM-dd-HHmmss")
        // Two connections may start (or fail) within a second.
        var url = directory.appending(path: "\(name).log")
        var number = 1
        while files.fileExists(atPath: url.path(percentEncoded: false)) {
            url = directory.appending(path: "\(name)-\(String(format: "%03d", number)).log")
            number += 1
        }
        guard files.createFile(atPath: url.path(percentEncoded: false), contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let handle = try FileHandle(forWritingTo: url)
        let used = Set(inUse.map(\.lastPathComponent))
        // Never the new one, whatever the clock said when the others were written.
        let others = all().filter { $0.lastPathComponent != url.lastPathComponent }
        for old in others.dropFirst(keep - 1) where !used.contains(old.lastPathComponent) {
            try? files.removeItem(at: old)
        }
        try? files.removeItem(at: latest)
        try? files.createSymbolicLink(
            atPath: latest.path(percentEncoded: false), withDestinationPath: url.lastPathComponent)
        return (url, handle)
    }

    /// The logs of an older version get names of the current kind, by when they were written.
    private func renameFormerLogs() {
        let files = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey]
        let found = (try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        for file in found
        where file.lastPathComponent.hasPrefix(Self.formerPrefix) && file.pathExtension == "log" {
            // Not the link to the newest log.
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true,
                let written = values.contentModificationDate
            else { continue }
            let name = Self.prefix + Self.formatted(written, "yyyy-MM-dd-HHmmss") + ".log"
            do {
                try files.moveItem(at: file, to: directory.appending(path: name))
            } catch {
                try? files.removeItem(at: file)  // written in the same second as another one
            }
        }
    }
}
