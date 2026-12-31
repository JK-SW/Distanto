/// What the log window shows and how its lists change (both apps draw it from this).
extension LogWindow {
    /// The window's title with the connection whose log it shows (each has its own).
    public static func windowTitle(_ title: String, connection: String?) -> String {
        guard let connection, !connection.isEmpty else { return title }
        return "\(title) – \(connection)"
    }

    /// What fills the window.
    public enum Page: Equatable, Sendable {
        /// No connection yet.
        case noConnection
        /// Details chosen, the client has not written anything yet.
        case nothingWritten
        case events
        case details
    }

    public static func page(importantOnly: Bool, hasLog: Bool, hasEvents: Bool) -> Page {
        if !hasLog, !hasEvents { return .noConnection }
        if !importantOnly { return hasLog ? .details : .nothingWritten }
        return .events
    }

    /// Copy Log copies what is shown: the important messages, or the whole log (its file).
    public static func canCopy(importantOnly: Bool, hasLog: Bool, hasEvents: Bool, hasLogFile: Bool) -> Bool {
        importantOnly ? hasEvents : hasLog || hasLogFile
    }

    /// Save Log saves both.
    public static func canSave(hasLog: Bool, hasEvents: Bool, hasLogFile: Bool) -> Bool {
        hasEvents || hasLog || hasLogFile
    }

    /// The important events to add to those shown; `nil`: others (a new connection), all again.
    public static func newEntries(
        shown: [ConnectionLog.Entry], now: [ConnectionLog.Entry]
    ) -> ArraySlice<ConnectionLog.Entry>? {
        // Whole entries: each connection numbers its events from 0 again.
        guard shown.count <= now.count, now.starts(with: shown) else { return nil }
        return now.dropFirst(shown.count)
    }

    /// How the shown client lines (their numbers) become `now`: the oldest dropped from the start,
    /// new ones added at the end (`LogBuffer` numbers them in order, never again).
    public struct LineChange: Equatable, Sendable {
        public let dropped: Int
        public let added: ArraySlice<LogBuffer.Line>
    }

    /// `nil`: nothing in common with what is shown (a new connection), all again.
    public static func lineChange(shown: ClosedRange<Int>?, now: [LogBuffer.Line]) -> LineChange? {
        guard let shown, let first = now.first?.id, let last = now.last?.id, first >= shown.lowerBound,
            first <= shown.upperBound + 1, last >= shown.upperBound
        else { return nil }
        return LineChange(dropped: first - shown.lowerBound, added: now.drop { $0.id <= shown.upperBound })
    }
}
