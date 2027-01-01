import DistantoKit
import Foundation
import Testing

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

struct SessionWindowPolicyTests {
    let office = UUID()
    let archive = UUID()

    @Test func keepsDistantoUntilTheDesktopAppears() {
        let policy = SessionWindowPolicy()
        #expect(!policy.forwardsActivation(windowVisible: false, modalOpen: false))
        #expect(policy.reopen(isActive: true) == .standard)
    }

    @Test func handsActivationToTheDesktop() {
        var policy = SessionWindowPolicy()
        policy.desktopUsed(office)
        #expect(policy.forwardsActivation(windowVisible: false, modalOpen: false))
        #expect(policy.reopen(isActive: true) == .showDesktop)
        // An inactive Distanto cannot hand over yet; it does once activated.
        #expect(policy.reopen(isActive: false) == .nothing)
    }

    @Test func keepsOpenWindowsAndAlertsInFront() {
        var policy = SessionWindowPolicy()
        policy.desktopUsed(office)
        #expect(!policy.forwardsActivation(windowVisible: true, modalOpen: false))
        #expect(!policy.forwardsActivation(windowVisible: false, modalOpen: true))
        #expect(SessionWindowPolicy.hidesMainWindow(editing: false))
        #expect(!SessionWindowPolicy.hidesMainWindow(editing: true))
    }

    @Test func bringsDistantoBackOnlyAfterTheDesktop() {
        var policy = SessionWindowPolicy()
        #expect(policy.sessionEnded(office, failed: true) == .nothing)  // its window never hid
        policy.desktopUsed(office)
        #expect(policy.sessionEnded(office, failed: false) == .mainWindow)
        #expect(!policy.isShowingDesktop)
        #expect(!policy.forwardsActivation(windowVisible: false, modalOpen: false))
    }

    @Test func theDockStandsForTheDesktopUsedLast() {
        var policy = SessionWindowPolicy()
        policy.desktopUsed(office)
        policy.desktopUsed(archive)
        #expect(policy.lastUsed == archive)
        policy.desktopUsed(office)
        #expect(policy.lastUsed == office && policy.desktops == [office, archive])
    }

    /// A new desktop that did not come forward (the user is in another one) is not the one used last.
    @Test func aNewDesktopCountsAsUsedOnceInFront() {
        var policy = SessionWindowPolicy()
        policy.desktopAppeared(office)
        #expect(policy.isShowingDesktop && policy.desktopToShow == office && policy.lastUsed == office)
        policy.desktopUsed(office)
        policy.desktopAppeared(archive)
        #expect(policy.lastUsed == office && policy.desktopToShow == archive)
        var closed = policy
        #expect(closed.sessionEnded(office, failed: false) == .desktop(archive))
        var gone = policy
        #expect(gone.sessionEnded(archive, failed: false) == .nothing && gone.desktopToShow == office)
        policy.desktopUsed(archive)
        #expect(policy.desktops == [archive, office] && policy.desktopToShow == archive)
        policy.desktopUsed(office)
        #expect(policy.desktopToShow == office)
        // Before the ones used earlier.
        let third = UUID()
        policy.desktopAppeared(third)
        #expect(policy.desktops == [office, third, archive])
    }

    @Test func theOtherDesktopFollowsOneThatEnded() {
        var both = SessionWindowPolicy()
        both.desktopUsed(office)
        both.desktopUsed(archive)
        var policy = both
        #expect(policy.sessionEnded(archive, failed: false) == .desktop(office))
        #expect(policy.sessionEnded(office, failed: false) == .mainWindow)
        // Closed from elsewhere: the one in front stays.
        policy = both
        #expect(policy.sessionEnded(office, failed: false) == .nothing)
        #expect(policy.lastUsed == archive)
        // Disconnected in Distanto's window: it stays in front.
        policy = both
        #expect(policy.sessionEnded(archive, failed: false, usingDistanto: true) == .nothing)
        #expect(policy.lastUsed == office)
        #expect(policy.sessionEnded(office, failed: false, usingDistanto: true) == .mainWindow)
        // An error is told in Distanto's window, also of a connection that never showed its desktop.
        policy = both
        #expect(policy.sessionEnded(office, failed: true) == .mainWindow)
        #expect(policy.sessionEnded(UUID(), failed: true) == .mainWindow)
        #expect(policy.sessionEnded(UUID(), failed: false) == .nothing)
    }

    @Test func handsOverAfterTheWaitOnlyWhenStillWanted() {
        let (office, archive, lab) = (UUID(), UUID(), UUID())
        var policy = SessionWindowPolicy()
        for id in [lab, office, archive] {
            policy.desktopAppeared(id)
            policy.desktopUsed(id)
        }
        #expect(policy.sessionEnded(archive, failed: false) == .desktop(office))
        #expect(policy.handsOver(to: office, front: .other))
        for front in [SessionWindowPolicy.Front.next, .distanto, .chosenApp] {
            #expect(!policy.handsOver(to: office, front: front))
        }
        var moved = policy
        moved.desktopUsed(lab)  // the user went to another one
        #expect(!moved.handsOver(to: office, front: .other))
        _ = policy.sessionEnded(office, failed: false)  // it ended too
        #expect(!policy.handsOver(to: office, front: .other))
    }

    @Test func onlyALaterSwitchToDistantoIsTheUsers() {
        let ended = ContinuousClock.now
        var handOver = HandOver(to: office, ended: ended)
        handOver.distantoActivated(at: ended + .milliseconds(45))  // macOS, one of its windows is open
        #expect(!handOver.userChoseDistanto)
        handOver.distantoActivated(at: ended + .milliseconds(400))
        #expect(handOver.userChoseDistanto)
        #expect(!handOver.userChoseApp)
    }

    @Test func onlyALaterSwitchToAnotherAppIsTheUsers() {
        let ended = ContinuousClock.now
        var handOver = HandOver(to: office, ended: ended)
        #expect(!handOver.userChoseApp)
        handOver.otherAppActivated(at: ended + .milliseconds(45))  // macOS, once the client is gone
        #expect(!handOver.userChoseApp)
        handOver.otherAppActivated(at: ended + .milliseconds(400))
        #expect(handOver.userChoseApp)
    }

    @Test func noticeShowsOverTheDesktopOnlyWhileReconnecting() {
        var policy = SessionWindowPolicy()
        #expect(!policy.showsReconnectNotice(for: office, phase: .reconnecting))  // no desktop yet
        policy.desktopUsed(office)
        #expect(policy.showsReconnectNotice(for: office, phase: .reconnecting))
        #expect(!policy.showsReconnectNotice(for: archive, phase: .reconnecting))
        #expect(!policy.showsReconnectNotice(for: office, phase: .connected))  // restored
        #expect(!policy.showsReconnectNotice(for: office, phase: .ended(.failed(.connectionLost))))
        #expect(!policy.showsReconnectNotice(for: office, phase: .ended(.closedByUser)))
    }

    @Test func noticeSitsInTheMiddleOfTheDesktopWindow() {
        // A window in the top left corner of a 1440×900 main display.
        let origin = SessionWindowPolicy.reconnectNoticeOrigin(
            window: CGRect(x: 0, y: 25, width: 800, height: 600), mainDisplayHeight: 900,
            size: CGSize(width: 380, height: 160))
        #expect(origin == CGPoint(x: 210, y: 900 - 325 - 80))
        // Full screen on a second display right of the main one.
        let fullScreen = SessionWindowPolicy.reconnectNoticeOrigin(
            window: CGRect(x: 1440, y: 0, width: 1920, height: 1080), mainDisplayHeight: 900,
            size: CGSize(width: 380, height: 160))
        #expect(fullScreen == CGPoint(x: 1440 + 960 - 190, y: 900 - 540 - 80))
    }

    @Test func noticeChecksOftenOnlyWhileTheWindowMoves() {
        var pace = NoticeFollowPace()
        #expect(pace.interval == NoticeFollowPace.idle)
        struct Check {
            let moved: Bool
            let now: Double
            let changes: Bool
            let interval: Double
        }
        let checks = [
            Check(moved: false, now: 0, changes: false, interval: NoticeFollowPace.idle),
            Check(moved: true, now: 0.5, changes: true, interval: NoticeFollowPace.moving),  // speeds up
            Check(moved: false, now: 1.0, changes: false, interval: NoticeFollowPace.moving),  // pause in the drag
            Check(moved: true, now: 1.2, changes: false, interval: NoticeFollowPace.moving),
            Check(moved: false, now: 2.1, changes: false, interval: NoticeFollowPace.moving),
            Check(moved: false, now: 2.2, changes: true, interval: NoticeFollowPace.idle),  // still for 1 s
        ]
        for check in checks {
            let changed = pace.checked(moved: check.moved, now: check.now)
            #expect(changed == check.changes, "at \(check.now)")
            #expect(pace.interval == check.interval, "at \(check.now)")
        }
    }
}
