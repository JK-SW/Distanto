public import Foundation

/// Which window is in front while connections run: Distanto's window until a remote desktop appears,
/// then that desktop (the client has no Dock icon, so Distanto stands for it). With more of them the
/// one used last; Distanto's window comes back when the last one ends or one ends with an error.
public struct SessionWindowPolicy: Equatable, Sendable {
    /// The connections whose remote desktop has a window, the one used last first.
    public private(set) var desktops: [UUID] = []
    public var isShowingDesktop: Bool { !desktops.isEmpty }
    /// The remote desktop the Dock icon and the app switcher stand for.
    public var lastUsed: UUID? { desktops.first }
    /// A desktop that just appeared and did not come forward yet (the system may refuse it, or the user
    /// edits a connection).
    private var arrived: UUID?
    /// The one Distanto hands the focus to: a new one, else the one used last.
    public var desktopToShow: UUID? { arrived ?? lastUsed }

    /// What a click on Distanto's Dock icon does.
    public enum Reopen: Equatable, Sendable {
        /// No remote desktop: the system's default (show Distanto's window).
        case standard
        /// Bring the remote desktop used last forward.
        case showDesktop
        /// Distanto is not active yet; it hands over once active (`forwardsActivation`).
        case nothing
    }

    /// What comes forward after a connection ended.
    public enum AfterEnd: Equatable, Sendable {
        case nothing
        case mainWindow
        case desktop(UUID)
    }

    public init() {}

    /// The remote desktop appeared. Until it comes forward, the one in front stays the one used last
    /// (closing that one shows the new one).
    public mutating func desktopAppeared(_ id: UUID) {
        desktops.removeAll { $0 == id }
        desktops.insert(id, at: min(1, desktops.count))
        arrived = id
    }

    /// The remote desktop is in front, or the user went to it.
    public mutating func desktopUsed(_ id: UUID) {
        arrived = nil
        desktops.removeAll { $0 == id }
        desktops.insert(id, at: 0)
    }

    /// - Parameters:
    ///   - failed: the connection ended with an error, which Distanto's window tells.
    ///   - usingDistanto: the user is in one of Distanto's own windows, which stays in front.
    public mutating func sessionEnded(_ id: UUID, failed: Bool, usingDistanto: Bool = false) -> AfterEnd {
        let hadDesktop = desktops.contains(id)
        let wasLastUsed = desktops.first == id
        desktops.removeAll { $0 == id }
        if arrived == id { arrived = nil }
        // Without a desktop: its window never hid, unless another desktop is in front of it.
        guard hadDesktop else { return failed && isShowingDesktop ? .mainWindow : .nothing }
        guard let next = desktops.first else { return .mainWindow }
        if failed { return .mainWindow }
        // One closed from elsewhere (Distanto's window, the Dock) changes nothing in front.
        return wasLastUsed && !usingDistanto ? .desktop(next) : .nothing
    }

    /// How long the next remote desktop waits after one ended (`AfterEnd.desktop`): macOS first removes
    /// the Space of a full-screen desktop that closed. Distanto activated meanwhile left its menu bar
    /// over the next desktop in full screen.
    public static let handOverDelay: Duration = .milliseconds(800)

    /// What the user has in front after that wait.
    public enum Front: Equatable, Sendable {
        /// The next remote desktop (macOS chose it).
        case next
        /// One of Distanto's own windows, also one that is just being opened.
        case distanto
        /// An app the user went to.
        case chosenApp
        /// Nothing the user asked for.
        case other
    }

    /// Whether Distanto still hands the focus to the remote desktop `id` after that wait: not when it
    /// ended too, or the user went to another one, to Distanto or to another app.
    public func handsOver(to id: UUID, front: Front) -> Bool { desktopToShow == id && front == .other }

    /// Whether Distanto's window hides when a remote desktop comes forward: not while the user edits
    /// a connection in it.
    public static func hidesMainWindow(editing: Bool) -> Bool { !editing }

    /// Whether Distanto, just activated (Dock, app switcher), hands the focus to the remote
    /// desktop. Not while one of its windows or a modal alert (e.g. quit and disconnect?) is open.
    public func forwardsActivation(windowVisible: Bool, modalOpen: Bool) -> Bool {
        isShowingDesktop && !windowVisible && !modalOpen
    }

    /// Whether a notice shows over the remote desktop: the connection broke and the client
    /// reconnects; meanwhile the desktop keeps its last picture and does not respond.
    public func showsReconnectNotice(for id: UUID, phase: SessionPhase?) -> Bool {
        desktops.contains(id) && phase == .reconnecting
    }

    /// Whether the reconnect notice is on screen now: only over the remote desktop, i.e. while the
    /// client is the active app and its window is visible (not minimized, not on another Space).
    /// Otherwise it would float over every other app until the client gives up.
    public static func reconnectNoticeVisible(window: DesktopWindow?, clientActive: Bool) -> Bool {
        clientActive && window?.isOnScreen == true
    }

    /// Where the reconnect notice goes so that it sits in the middle of the remote desktop window
    /// (in full screen, the middle of that screen).
    /// - Parameters:
    ///   - window: the desktop window's frame as the window server reports it (origin at the top
    ///     left of the main display, y downwards).
    ///   - mainDisplayHeight: the height of the main display (the one with the menu bar origin).
    ///   - size: the notice's size.
    /// - Returns: the notice's origin in AppKit coordinates (origin at the bottom left, y upwards).
    public static func reconnectNoticeOrigin(window: CGRect, mainDisplayHeight: CGFloat, size: CGSize) -> CGPoint {
        CGPoint(
            x: (window.midX - size.width / 2).rounded(),
            y: (mainDisplayHeight - window.midY - size.height / 2).rounded())
    }

    public func reopen(isActive: Bool) -> Reopen {
        guard isShowingDesktop else { return .standard }
        return isActive ? .showDesktop : .nothing
    }
}

/// The next remote desktop waits for the focus after one ended (`SessionWindowPolicy.handOverDelay`).
public struct HandOver: Equatable, Sendable {
    /// macOS puts an app in front by itself within 45 ms after the client ended (measured); a later
    /// change is the user's (app switcher, click, swipe to another Space).
    static let systemChoice: Duration = .milliseconds(250)

    public let desktop: UUID
    public let ended: ContinuousClock.Instant
    /// The user went to another app meanwhile.
    public private(set) var userChoseApp = false
    /// The user went to Distanto meanwhile.
    public private(set) var userChoseDistanto = false

    public init(to desktop: UUID, ended: ContinuousClock.Instant) {
        self.desktop = desktop
        self.ended = ended
    }

    /// An app other than Distanto and its remote desktops came forward.
    public mutating func otherAppActivated(at time: ContinuousClock.Instant) {
        if isUsers(at: time) { userChoseApp = true }
    }

    /// Distanto came forward; macOS may choose it by itself too (one of its windows is open).
    public mutating func distantoActivated(at time: ContinuousClock.Instant) {
        if isUsers(at: time) { userChoseDistanto = true }
    }

    private func isUsers(at time: ContinuousClock.Instant) -> Bool { time - ended >= Self.systemChoice }
}

/// How often the reconnect notice looks where the remote desktop window is. macOS reports moves of
/// another app's window only through the Accessibility API (a permission the user would have to
/// give), so the notice checks: rarely while the window stays put, often while it moves.
public struct NoticeFollowPace: Equatable, Sendable {
    /// Seconds between checks while the window stays put.
    public static let idle: Double = 0.5
    /// Seconds between checks while the window moves (smooth enough to follow a drag).
    public static let moving: Double = 1.0 / 30
    /// Seconds without a move after which the checks slow down again.
    public static let settle: Double = 1

    public private(set) var interval = idle
    private var lastMove: Double?

    public init() {}

    /// Records one check and returns whether the interval changed.
    /// - Parameters:
    ///   - moved: the window was somewhere else than at the check before.
    ///   - now: the time of the check in seconds (any steady clock).
    public mutating func checked(moved: Bool, now: Double) -> Bool {
        if moved { lastMove = now }
        let next = lastMove.map { now - $0 < Self.settle } == true ? Self.moving : Self.idle
        defer { interval = next }
        return next != interval
    }
}
