internal import CPCSC
import DistantoKit
import Foundation

/// The readers and the cards in them through pcsc-lite (on macOS CryptoTokenKit reports them): a
/// thread waits in `SCardGetStatusChange` for a card put in or taken out and for readers plugged in
/// or out, and reports each change to the card monitor (`CardEvent`). The monitor then checks the
/// cards (`PKCS11CardReading`); nothing reads a card here.
final class LinuxCardWatch: Sendable {
    /// A reader's state as pcsc-lite gives it: the card's flags and, in the upper 16 bits, a count
    /// of the card events (a card taken out and put back between two waits changes only that).
    typealias ReaderState = UInt

    /// Changes this close together are one: reading the cards takes seconds, a new change drops it.
    static let settleTime: Duration = .seconds(1)

    private let context = PCSCContext()

    @MainActor
    init(logger: AppLogger, report: @escaping @MainActor @Sendable (CardEvent) -> Void) {
        let context = context
        let settling = Settling()
        let thread = Thread {
            Self.watch(context: context, logger: logger) { changes, first in
                // The main queue keeps the rounds in order (a card out, then in, must not arrive reversed).
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        // The monitor reads the cards when it starts: the cards found then are no change
                        // (which would make its check outdated); only whether one is being read.
                        if !first {
                            for change in changes.readers { report(.reader(change.name, cardIn: change.cardIn)) }
                        }
                        report(.cardInSomeReader(changes.cardInSomeReader))
                        if !first, changes.cardsToRead { settling.after(Self.settleTime) { report(.tokensChanged) } }
                    }
                }
            }
        }
        thread.name = "Smart card readers"
        thread.start()
    }

    deinit {
        context.stop()
    }

    /// What changed in one round: the readers whose card came or went, and whether any reader holds a
    /// card that answers (`holdsCard`).
    struct Changes: Sendable, Equatable {
        var readers: [(name: String, cardIn: Bool)]
        var cardInSomeReader: Bool

        /// The cards are read again: some came or went, or a card started answering. Not when a card
        /// in a reader only stopped answering for a moment (e.g. after a reset, during a session).
        var cardsToRead: Bool { !readers.isEmpty || cardInSomeReader }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.cardInSomeReader == rhs.cardInSomeReader
                && lhs.readers.elementsEqual(rhs.readers) { $0.name == $1.name && $0.cardIn == $1.cardIn }
        }
    }

    static func cardIn(_ state: ReaderState) -> Bool { state & ReaderState(SCARD_STATE_PRESENT) != 0 }
    /// A card is in the reader and answers: a mute one (e.g. inserted the wrong way round) is in
    /// (`cardIn`: taking it out is a removal) but no card to read, as on macOS (`ReaderSlots.State.holdsCard`).
    static func holdsCard(_ state: ReaderState) -> Bool { cardIn(state) && state & ReaderState(SCARD_STATE_MUTE) == 0 }
    static func events(_ state: ReaderState) -> ReaderState { state >> 16 }

    /// The changes between what the readers held before and now (`nil`: no card came or went). A
    /// reader unplugged with its card counts as the card taken out; a card taken out and put back
    /// (or replaced) between two waits as taken out and put in. After pcscd restarted (`afterRestart`)
    /// its counts start anew and a card may have been replaced meanwhile: each card still in a reader
    /// counts as taken out and put in (it is read again).
    static func changes(
        from before: [String: ReaderState], to now: [String: ReaderState], afterRestart: Bool = false
    ) -> Changes? {
        var readers: [(name: String, cardIn: Bool)] = []
        for name in Set(before.keys).union(now.keys).sorted() {
            let was = before[name].map(cardIn) ?? false
            let isIn = now[name].map(cardIn) ?? false
            if was != isIn {
                readers.append((name, isIn))
            } else if isIn, afterRestart || events(before[name] ?? 0) != events(now[name] ?? 0) {
                readers += [(name, false), (name, true)]
            }
        }
        let holds = now.values.contains(where: holdsCard)
        // A mute card that starts answering (or stops) changes only whether a card is to be read.
        guard !readers.isEmpty || holds != before.values.contains(where: holdsCard) else { return nil }
        return Changes(readers: readers, cardInSomeReader: holds)
    }

    /// Runs until `stop`. pcscd may be started on demand or restarted: the context is made again,
    /// after a pause when it failed (not to spin).
    private static func watch(
        context: PCSCContext, logger: AppLogger, report: @Sendable (_ changes: Changes, _ first: Bool) -> Void
    ) {
        var known: [String: ReaderState] = [:]
        var first = true
        var resumed = false
        while !context.isStopped {
            guard context.establish() else {
                // No pcscd (yet): the monitor's first check found no card, the first readers found are news.
                first = false
                resumed = true  // a pcscd started later counts the card events anew
                Thread.sleep(forTimeInterval: 2)
                continue
            }
            var failed = false
            var serviceLost = false
            while !context.isStopped {
                guard
                    let now = context.waitForChange(
                        after: known, logger: logger, failed: &failed, serviceLost: &serviceLost)
                else { break }
                if let changes = changes(from: known, to: now, afterRestart: resumed) {
                    let some = changes.cardInSomeReader
                    logger.info("Readers: \(changes.readers.count) changed, card in some reader: \(public: some)")
                    report(changes, first)
                }
                first = false
                resumed = false
                known = now
            }
            context.release()
            // Only another pcscd counts the card events anew (`changes(afterRestart:)`); after another
            // error the same one still counts them.
            if serviceLost { resumed = true }
            if failed, !context.isStopped { Thread.sleep(forTimeInterval: 2) }
        }
    }
}

/// The last of changes close together, after they settled (main actor).
@MainActor
private final class Settling {
    private var pending: Task<Void, Never>?

    nonisolated init() {}

    func after(_ time: Duration, _ action: @escaping @MainActor () -> Void) {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: time)
            guard !Task.isCancelled else { return }
            action()
        }
    }
}

/// The pcsc-lite context of the watching thread; `stop` (any thread) ends its wait.
private final class PCSCContext: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: SCARDCONTEXT?
    private var stopped = false

    var isStopped: Bool { lock.withLock { stopped } }

    func establish() -> Bool {
        var context: SCARDCONTEXT = 0
        guard SCardEstablishContext(DWORD(SCARD_SCOPE_USER), nil, nil, &context) == SCARD_S_SUCCESS else {
            return false
        }
        return lock.withLock {
            guard !stopped else {
                SCardReleaseContext(context)
                return false
            }
            handle = context
            return true
        }
    }

    func release() {
        lock.withLock {
            if let handle { SCardReleaseContext(handle) }
            handle = nil
        }
    }

    func stop() {
        lock.withLock {
            stopped = true
            if let handle { SCardCancel(handle) }
        }
    }

    /// Waits until a card or a reader changes and returns the readers' states then; returns at once
    /// when the readers differ from `known` (the first round). `nil`: the context is gone (pcscd
    /// stopped, or `stop`); `failed` then says whether it was an error, `serviceLost` whether pcscd
    /// is gone (stopped or restarted).
    func waitForChange(
        after known: [String: LinuxCardWatch.ReaderState], logger: AppLogger, failed: inout Bool,
        serviceLost: inout Bool
    ) -> [String: LinuxCardWatch.ReaderState]? {
        guard let context = lock.withLock({ handle }) else { return nil }
        var error: LONG = SCARD_S_SUCCESS
        guard let names = readers(context, error: &error) else {
            serviceLost = Self.isServiceLost(error)
            // pcscd stopped or restarted: not every card taken out; the context is made again.
            failed = true
            logger.error("Listing the readers failed")
            return nil
        }
        // The reader names stay allocated during the wait; the last entry asks for readers plugged in or out.
        let pointers = (names + [#"\\?PnP?\Notification"#]).map { strdup($0) }
        defer { pointers.forEach { free($0) } }
        // Readers came or went (or the first round): ask about all, which answers at once.
        let fresh = Set(known.keys) != Set(names)
        if fresh, names.isEmpty { return [:] }
        var states = pointers.enumerated().map { index, name in
            var state = SCARD_READERSTATE()
            state.szReader = UnsafePointer(name)
            if index == names.count {
                state.dwCurrentState = DWORD(names.count) << 16  // pcsc-lite: the number of readers known
            } else if fresh {
                state.dwCurrentState = DWORD(SCARD_STATE_UNAWARE)
            } else {
                // The last state as pcsc-lite gave it, with its event count (it waits for a change of it).
                state.dwCurrentState = DWORD(known[names[index]] ?? 0) & ~DWORD(SCARD_STATE_CHANGED)
            }
            return state
        }
        // A few seconds at a time: a `stop` just before the wait would cancel nothing.
        let result = SCardGetStatusChange(context, 2000, &states, DWORD(states.count))
        switch result {
        case SCARD_S_SUCCESS: return current(states, names)
        case SCARD_E_TIMEOUT: return known
        default:
            failed = result != SCARD_E_CANCELLED
            serviceLost = Self.isServiceLost(result)
            if failed { logger.error("Waiting for the readers failed: \(Int(truncatingIfNeeded: result))") }
            return nil
        }
    }

    private func current(_ states: [SCARD_READERSTATE], _ names: [String]) -> [String: LinuxCardWatch.ReaderState] {
        var now: [String: LinuxCardWatch.ReaderState] = [:]
        for (index, name) in names.enumerated() {
            let state = states[index].dwEventState == 0 ? states[index].dwCurrentState : states[index].dwEventState
            now[name] = LinuxCardWatch.ReaderState(state & ~DWORD(SCARD_STATE_CHANGED))
        }
        return now
    }

    private static func isServiceLost(_ result: LONG) -> Bool {
        result == SCARD_E_NO_SERVICE || result == SCARD_E_SERVICE_STOPPED
    }

    /// The names of the readers plugged in now (none: an empty list); `nil` when pcscd cannot say
    /// (`error`: why).
    private func readers(_ context: SCARDCONTEXT, error: inout LONG) -> [String]? {
        var listed: [CChar]?
        for _ in 0..<3 where listed == nil {  // a reader plugged in between the two calls makes it longer
            var length: DWORD = 0
            let sized = SCardListReaders(context, nil, nil, &length)
            if sized == SCARD_E_NO_READERS_AVAILABLE { return [] }
            guard sized == SCARD_S_SUCCESS else {
                error = sized
                return nil
            }
            var buffer = [CChar](repeating: 0, count: Int(length))
            let result = SCardListReaders(context, nil, &buffer, &length)
            if result == SCARD_E_NO_READERS_AVAILABLE { return [] }
            if result == SCARD_S_SUCCESS {
                listed = buffer
            } else if result != SCARD_E_INSUFFICIENT_BUFFER {
                error = result
                return nil
            }
        }
        guard let buffer = listed else { return nil }
        // A list of NUL terminated names ending with an empty one.
        return buffer.split(separator: 0).compactMap {
            String(bytes: $0.map { UInt8(bitPattern: $0) }, encoding: .utf8)
        }
    }
}
