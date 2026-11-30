public import Foundation

extension LogWindow {
    /// Shows the important messages (else the details); remembered, so whoever turned it off for
    /// troubleshooting keeps the details.
    public static let importantOnlyKey = "LogImportantMessagesOnly"

    /// "16:38:29  ⚠ The connection was interrupted. Reconnecting…", one message per line, as the
    /// window shows them (Copy Log, the saved archive).
    /// - Parameter message: the event's sentence in the app's language.
    public static func importantText(
        _ entries: [ConnectionLog.Entry], message: (ConnectionLogEvent) -> String?
    ) -> String {
        entries.map { entry in
            let mark =
                switch entry.event.severity {
                case .info: ""
                case .warning: "⚠ "
                case .error: "✖ "
                }
            let text: String =
                if case .unknown(let text, _) = entry.event { text } else { message(entry.event) ?? "" }
            return "\(entry.time)  \(mark)\(text)"
        }
        .joined(separator: "\n") + "\n"
    }

    /// The whole log as the client wrote it, from its file (with the command line; read off the
    /// main thread), or the lines kept in memory (only the most recent ones).
    public static func wholeLog(file: URL?, lines: [String]) async -> Data {
        let data = await Task.detached { file.flatMap { try? Data(contentsOf: $0) } }.value
        return data ?? Data(lines.joined(separator: "\n").utf8)
    }
}

extension LogArchive {
    /// What the archive holds, before the names are taken out.
    public struct Contents: Sendable {
        /// The client's whole log (`LogWindow.wholeLog`).
        public var log: Data
        public var important: String
        public var diagnostics: String

        public init(log: Data, important: String, diagnostics: String) {
            self.log = log
            self.important = important
            self.diagnostics = diagnostics
        }
    }

    /// Saves the archive of the log: the important messages, the client's whole log and the
    /// diagnostic information, without the names of the computer, the gateway and the account
    /// (`LogAnonymizer`, also those the log's command line gives). Written atomically: an existing
    /// file is replaced only by a complete archive. Slow (the whole log): not on the main thread.
    public static func save(
        to target: URL, folder: String, _ contents: Contents, anonymizer: LogAnonymizer
    ) throws {
        // Bytes that are not UTF-8 are replaced: on purpose not the failable initializer, which
        // would drop the whole log.
        // swiftlint:disable:next optional_data_string_conversion
        let text = String(decoding: contents.log, as: UTF8.self)
        let names = anonymizer.adding(commandLine: text)
        let archive = try make(
            folder: folder,
            files: [
                (importantName, Data(names.anonymize(contents.important).utf8)),
                (logName, Data(names.anonymize(text).utf8)),
                (diagnosticsName, Data(contents.diagnostics.utf8)),
            ])
        try archive.write(to: target, options: .atomic)
    }
}
