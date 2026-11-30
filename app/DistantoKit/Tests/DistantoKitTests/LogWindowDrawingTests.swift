import Testing

@testable import DistantoKit

/// What the log window shows and how its lists change.
struct LogWindowDrawingTests {
    @Test func choosesThePage() {
        #expect(LogWindow.page(importantOnly: true, hasLog: false, hasEvents: false) == .noConnection)
        #expect(LogWindow.page(importantOnly: false, hasLog: false, hasEvents: false) == .noConnection)
        #expect(LogWindow.page(importantOnly: false, hasLog: false, hasEvents: true) == .nothingWritten)
        #expect(LogWindow.page(importantOnly: true, hasLog: false, hasEvents: true) == .events)
        #expect(LogWindow.page(importantOnly: false, hasLog: true, hasEvents: true) == .details)
        #expect(LogWindow.Page.events.emptyText == nil && LogWindow.Page.noConnection.emptyText != nil)
    }

    @Test func copiesAndSavesOnlyWhatThereIs() {
        #expect(!LogWindow.canCopy(importantOnly: true, hasLog: true, hasEvents: false, hasLogFile: true))
        #expect(LogWindow.canCopy(importantOnly: true, hasLog: false, hasEvents: true, hasLogFile: false))
        // The whole log from its file, also when no line is kept in memory.
        #expect(LogWindow.canCopy(importantOnly: false, hasLog: false, hasEvents: false, hasLogFile: true))
        #expect(!LogWindow.canCopy(importantOnly: false, hasLog: false, hasEvents: true, hasLogFile: false))
        #expect(!LogWindow.canSave(hasLog: false, hasEvents: false, hasLogFile: false))
        #expect(LogWindow.canSave(hasLog: false, hasEvents: true, hasLogFile: false))
    }

    /// New events are added; another connection (numbered from 0 again) shows all anew.
    @Test func addsOnlyNewEvents() {
        let first: [ConnectionLog.Entry] = [
            .init(id: 0, time: "10:00:00", event: .connecting), .init(id: 1, time: "10:00:05", event: .desktopShown),
        ]
        let more = first + [.init(id: 2, time: "10:01:00", event: .connectionInterrupted)]
        #expect(LogWindow.newEntries(shown: first, now: more).map(Array.init) == [more[2]])
        #expect(LogWindow.newEntries(shown: [], now: first).map(Array.init) == first)
        let next: [ConnectionLog.Entry] = [
            .init(id: 0, time: "10:05:00", event: .connecting), .init(id: 1, time: "10:05:05", event: .desktopShown),
            .init(id: 2, time: "10:05:09", event: .signedIn),
        ]
        #expect(LogWindow.newEntries(shown: first, now: next) == nil)
        #expect(LogWindow.newEntries(shown: more, now: first) == nil)
    }

    /// Old lines dropped from the start, new ones added: only those change; anything else anew.
    @Test func changesOnlyTheLinesThatChanged() {
        var buffer = LogBuffer(capacity: 10)
        for index in 0..<8 { buffer.append("line \(index)") }
        let shown = 0...7
        #expect(LogWindow.lineChange(shown: shown, now: buffer.lines) == .init(dropped: 0, added: []))
        for index in 8..<11 { buffer.append("line \(index)") }  // 11 lines: the oldest go at 11
        let change = LogWindow.lineChange(shown: shown, now: buffer.lines)
        #expect(change?.dropped == 1 && change?.added.map(\.text) == ["line 8", "line 9", "line 10"])
        #expect(LogWindow.lineChange(shown: nil, now: buffer.lines) == nil)
        // A new connection: the lines are removed, the new ones numbered on.
        buffer.removeAll()
        #expect(LogWindow.lineChange(shown: 1...10, now: buffer.lines) == nil)
        for index in 0..<3 { buffer.append("next \(index)") }
        let next = LogWindow.lineChange(shown: 1...10, now: buffer.lines)
        #expect(next?.dropped == 10 && next?.added.count == 3)
        // Lines no longer shown in between (more than the window kept): all anew.
        #expect(LogWindow.lineChange(shown: 1...5, now: buffer.lines) == nil)
    }
}
