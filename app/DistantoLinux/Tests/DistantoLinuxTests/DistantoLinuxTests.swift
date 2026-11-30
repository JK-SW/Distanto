import DistantoKit
import Foundation
import Testing

@testable import DistantoLinux

struct LinuxPathsTests {
    /// Installed as `/usr/bin/distanto`, the client is in `/usr/lib/distanto` (`scripts/common.sh`).
    @Test func theHelperIsNextToTheInstalledApp() {
        guard ProcessInfo.processInfo.environment["DISTANTO_HELPER"] == nil else { return }
        let helper = LinuxPaths.helper(executable: URL(filePath: "/usr/bin/distanto"))
        #expect(helper.standardizedFileURL.path(percentEncoded: false) == "/usr/lib/distanto/")
        #expect(
            FreeRDPCommand.LinuxHelper.client(in: helper).standardizedFileURL.path
                == "/usr/lib/distanto/bin/sdl-freerdp")
    }

    @MainActor @Test func theCatalogIsLookedForWhereItIsInstalled() {
        let locations = Texts.catalogLocations.map(\.standardizedFileURL.lastPathComponent)
        #expect(locations.allSatisfy { $0 == "Localizable.xcstrings" })
        #expect(Texts.catalogLocations.contains { $0.path(percentEncoded: false).contains("/share/distanto/") })
    }
}

struct LinuxLookTests {
    @Test func tonesUseLibadwaitasStyles() {
        let tones: [StatusTone] = [.success, .warning, .error, .info, .neutral]
        #expect(tones.map(\.styleClass) == ["success", "warning", "error", "accent", "dim-label"])
    }

    @Test func theLogHidesPrivateValues() {
        let line = LinuxLog.line(category: "app", level: .error, "Gateway \(hashed: "rdg.example.com") failed")
        #expect(line.hasPrefix("distanto[app] error: Gateway <hash: ") && line.hasSuffix("> failed\n"))
        #expect(!line.contains("example.com"))
        #expect(LinuxLog.writesInfo(environment: [:]))  // debug build: always
    }
}

struct LinuxCardWatchTests {
    typealias Changes = LinuxCardWatch.Changes

    static let empty: UInt = 0x10
    /// A card in the reader after `events` card events.
    static func card(_ events: UInt) -> UInt { 0x20 | events << 16 }

    /// What the card monitor hears from the readers: each card put in or taken out, a reader
    /// unplugged with its card as the card taken out, a card replaced between two waits as taken out
    /// and put in, and whether any reader still holds one.
    @Test func reportsTheCardsThatCameOrWent() {
        #expect(LinuxCardWatch.changes(from: [:], to: ["A": Self.empty]) == nil)
        #expect(
            LinuxCardWatch.changes(from: [:], to: ["A": Self.card(1), "B": Self.empty])
                == Changes(readers: [("A", true)], cardInSomeReader: true))
        #expect(LinuxCardWatch.changes(from: ["A": Self.card(1)], to: ["A": Self.card(1), "B": Self.empty]) == nil)
        #expect(
            LinuxCardWatch.changes(from: ["A": Self.card(1), "B": Self.card(1)], to: ["B": Self.empty])
                == Changes(readers: [("A", false), ("B", false)], cardInSomeReader: false))
        #expect(
            LinuxCardWatch.changes(
                from: ["A": Self.card(1), "B": Self.empty], to: ["A": Self.card(1), "B": Self.card(2)])
                == Changes(readers: [("B", true)], cardInSomeReader: true))
        // Taken out and put back (or another card) while the app was not waiting.
        #expect(
            LinuxCardWatch.changes(from: ["A": Self.card(1)], to: ["A": Self.card(3)])
                == Changes(readers: [("A", false), ("A", true)], cardInSomeReader: true))
        // After pcscd restarted its counts start anew and a card may have been replaced meanwhile:
        // each card still in a reader counts as taken out and put in, also with the same count.
        let readers = ["A": Self.card(5), "B": Self.empty]
        #expect(
            LinuxCardWatch.changes(from: readers, to: readers, afterRestart: true)
                == Changes(readers: [("A", false), ("A", true)], cardInSomeReader: true))
        #expect(
            LinuxCardWatch.changes(from: ["A": Self.card(5)], to: ["A": Self.empty], afterRestart: true)
                == Changes(readers: [("A", false)], cardInSomeReader: false))
        #expect(LinuxCardWatch.changes(from: ["A": Self.empty], to: ["A": Self.empty], afterRestart: true) == nil)
        // Other flags (in use by the session, unresponsive) are no card change.
        #expect(LinuxCardWatch.changes(from: ["A": Self.card(1)], to: ["A": Self.card(1) | 0x100]) == nil)
    }
}

struct LinuxPINMessagesTests {
    /// Each event of the PIN dialog has its own D-Bus signal, read back as the same event.
    @Test func everyEventHasItsSignal() {
        let signals = PINDialogEvent.allCases.map(LinuxPINMessages.signal)
        #expect(Set(signals).count == PINDialogEvent.allCases.count && !signals.contains(LinuxPINMessages.closeSignal))
        for event in PINDialogEvent.allCases {
            #expect(LinuxPINMessages.event(signal: LinuxPINMessages.signal(event)) == event)
        }
        #expect(LinuxPINMessages.event(signal: LinuxPINMessages.closeSignal) == nil)
        // D-Bus member names: letters only here.
        #expect(signals.allSatisfy { $0.allSatisfy(\.isLetter) })
    }
}
