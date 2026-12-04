internal import CAdw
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

    /// `share/distanto/version` next to the installed app (`scripts/stage-linux.sh`); without it, a
    /// build from the sources.
    @Test func theVersionIsTheInstalledOne() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "distanto-version-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let executable = root.appending(path: "usr/bin/distanto")
        let share = root.appending(path: "usr/share/distanto", directoryHint: .isDirectory)
        #expect(LinuxPaths.version(executable: executable) == "development")
        // `bin/..` is resolved by the file system: bin exists, as where the app is installed.
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: share, withIntermediateDirectories: true)
        try Data("\n".utf8).write(to: share.appending(path: "version"))
        #expect(LinuxPaths.version(executable: executable) == "development")
        try Data("1.2.3\n".utf8).write(to: share.appending(path: "version"))
        #expect(LinuxPaths.version(executable: executable) == "1.2.3")
    }

    /// `share/distanto/icons` next to the installed app (`scripts/stage-linux.sh`), the sources in a debug build.
    @MainActor @Test func theIconsAreLookedForWhereTheyAreInstalled() {
        let locations = AppStyle.iconLocations.map { $0.path(percentEncoded: false) }
        #expect(locations.first?.hasSuffix("/share/distanto/icons") == true)
        #expect(locations.contains { $0.hasSuffix("/DistantoLinux/Resources/icons") })
    }

    /// Every icon the code names is in `Resources/icons` (the app's own `distanto-…` ones, and copies
    /// of the system's as fallbacks where the desktop's theme lacks them, e.g. Adwaita 48 dropped some),
    /// and every one there is symbolic (GTK colours it like the theme's) and used. Only names written
    /// out in full are found: an icon's name is never put together at run time.
    @Test func everyIconTheAppNamesIsShipped() throws {
        let package = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardized
        let sources = package.appending(path: "Sources/DistantoLinux")
        var named = Set<String>()
        let sourceFiles = FileManager.default.enumerator(atPath: sources.path)?.compactMap { $0 as? String } ?? []
        for file in sourceFiles where file.hasSuffix(".swift") {
            let text = try String(contentsOf: sources.appending(path: file), encoding: .utf8)
            for match in text.matches(of: /"([a-z][a-z0-9-]*-symbolic)"/) { named.insert(String(match.1)) }
        }
        let files = try FileManager.default.contentsOfDirectory(
            atPath: package.appending(path: "Resources/icons/hicolor/scalable/actions").path)
        #expect(named.contains("distanto-card-symbolic") && named.contains("dialog-warning-symbolic"))
        #expect(Set(files) == Set(named.map { "\($0).svg" }))
    }

    /// About links the components' licenses the package installs (`share/doc/distanto`), when present.
    @MainActor @Test func aboutLinksTheInstalledNotices() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "distanto-about-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let executable = root.appending(path: "usr/bin/distanto")
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        #expect(AboutDialog.noticesFile(executable: executable) == nil)
        let doc = root.appending(path: "usr/share/doc/distanto", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: doc, withIntermediateDirectories: true)
        try Data("notices\n".utf8).write(to: doc.appending(path: "ThirdPartyNotices.txt"))
        #expect(AboutDialog.noticesFile(executable: executable)?.lastPathComponent == "ThirdPartyNotices.txt")
    }

    @MainActor @Test func theCatalogIsLookedForWhereItIsInstalled() {
        let locations = Texts.catalogLocations.map(\.standardizedFileURL.lastPathComponent)
        #expect(locations.allSatisfy { $0 == "Localizable.xcstrings" })
        #expect(Texts.catalogLocations.contains { $0.path(percentEncoded: false).contains("/share/distanto/") })
    }
}

struct LinuxLookTests {
    @MainActor @Test func thePINDialogIsShownAsTheApp() {
        let program = g_get_prgname().map { String(cString: $0) }
        let name = g_get_application_name().map { String(cString: $0) }
        defer {  // as they were for the other tests
            if let program { g_set_prgname(program) }
            if let name { g_set_application_name(name) }
        }
        PINWindow.nameAsTheApp()
        #expect(g_get_prgname().map { String(cString: $0) } == LinuxPaths.applicationID)
        #expect(g_get_application_name().map { String(cString: $0) } == "Distanto")
    }

    @Test func tonesUseLibadwaitasStyles() {
        let tones: [StatusTone] = [.success, .warning, .error, .info, .neutral]
        #expect(tones.map(\.styleClass) == ["success", "warning", "error", "accent", "dim-label"])
    }

    /// The card's notices use the macOS app's symbols: a date for the certificate, the card when
    /// none is inserted, a warning otherwise.
    @Test func cardNoticesHaveTheirIcons() {
        #expect(CardReadiness.expired.noticeIcon == "x-office-calendar-symbolic")
        #expect(CardReadiness.noCard.noticeIcon == "distanto-card-symbolic")
        #expect(CardReadiness.noMiddleware.noticeIcon == "dialog-warning-symbolic")
        #expect(CardReadiness.needsReinsert.noticeIcon == "dialog-warning-symbolic")
    }

    /// Every failure has an icon of the desktop's theme (the macOS app's symbols).
    @Test func failuresHaveTheirIcons() {
        let symbols: [FailureSymbol] = [.untrusted, .weakerSecurity, .account, .time, .card, .network, .problem]
        #expect(Set(symbols.map(\.iconName)).count == symbols.count)
        #expect(symbols.allSatisfy { $0.iconName.hasSuffix("-symbolic") })
        #expect(SessionFailure.wrongPIN.symbol.iconName == "auth-smartcard-symbolic")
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
        // A mute card (e.g. the wrong way round) is put in and taken out, but holds nothing to read;
        // once it answers, there is a card to read.
        let mute = Self.card(1) | 0x200
        #expect(
            LinuxCardWatch.changes(from: ["A": Self.empty], to: ["A": mute])
                == Changes(readers: [("A", true)], cardInSomeReader: false))
        #expect(
            LinuxCardWatch.changes(from: ["A": mute], to: ["A": Self.card(1)])
                == Changes(readers: [], cardInSomeReader: true))
        #expect(LinuxCardWatch.changes(from: ["A": mute], to: ["A": Self.card(1)])?.cardsToRead == true)
        // A card that stops answering for a moment (after a reset) is not read again, nor taken out.
        let quiet = LinuxCardWatch.changes(from: ["A": Self.card(1)], to: ["A": mute])
        #expect(quiet == Changes(readers: [], cardInSomeReader: false) && quiet?.cardsToRead == false)
        #expect(
            LinuxCardWatch.changes(from: ["A": mute], to: ["A": Self.empty])
                == Changes(readers: [("A", false)], cardInSomeReader: false))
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

struct LinuxNetworkWatchTests {
    /// The routers of the default routes, read from the kernel's table (hex, little-endian).
    @Test func readsTheDefaultRouters() {
        let table = """
            Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT
            enp1s0\t00000000\t0100A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0
            enp1s0\t0000A8C0\t00000000\t0001\t0\t0\t100\t00FFFFFF\t0\t0\t0
            wlan0\t00000000\t01000A0A\t0003\t0\t0\t600\t00000000\t0\t0\t0
            """
        #expect(LinuxNetworkWatch.defaultRouters(table) == ["enp1s0 192.168.0.1", "wlan0 10.10.0.1"])
        #expect(LinuxNetworkWatch.defaultRouters("Iface\tDestination\tGateway\n").isEmpty)
    }

    /// The interfaces in use, without the loopback.
    @Test func listsTheInterfacesInUse() {
        let interfaces = LinuxNetworkWatch.interfaces()
        #expect(!interfaces.contains("lo") && interfaces == interfaces.sorted())
    }
}

extension LinuxNetworkWatchTests {
    /// The IPv6 default routes' routers (an IPv6-only network changes them too).
    @Test func readsTheIPv6DefaultRouters() {
        let none = String(repeating: "0", count: 32)
        let table = [
            [
                none, "00", none, "00", "fe800000000000000000000000000001", "00000064", "00000001", "0", "00000003",
                "wlan0",
            ],
            [
                "20010db8000000000000000000000000", "40", none, "00", none, "00000100", "00000001", "0", "00000001",
                "wlan0",
            ],
            [none, "00", none, "00", none, "ffffffff", "00000001", "0", "00200200", "lo"],
        ].map { $0.joined(separator: " ") }.joined(separator: "\n")
        #expect(LinuxNetworkWatch.defaultIPv6Routers(table) == ["wlan0 fe80:0000:0000:0000:0000:0000:0000:0001"])
        #expect(LinuxNetworkWatch.defaultIPv6Routers("").isEmpty)
    }
}

/// What a D-Bus signal carries, read as the app reads it.
struct DBusSignalsTests {
    static func tuple(_ children: [OpaquePointer?]) -> OpaquePointer? {
        var children = children
        let tuple = g_variant_new_tuple(&children, gsize(children.count))
        return g_variant_ref_sink(tuple)
    }

    @Test func readsTheOnlyArgumentOfItsType() throws {
        let text = try #require(Self.tuple([g_variant_new_string("session")]))
        defer { g_variant_unref(text) }
        let argument = try #require(DBusSignals.onlyArgument(text, type: "s"))
        #expect(String(cString: g_variant_get_string(argument, nil)) == "session")
        g_variant_unref(argument)
        #expect(DBusSignals.onlyArgument(text, type: "b") == nil)

        let two = try #require(Self.tuple([g_variant_new_string("a"), g_variant_new_string("b")]))
        defer { g_variant_unref(two) }
        #expect(DBusSignals.onlyArgument(two, type: "s") == nil)
        #expect(DBusSignals.onlyArgument(nil, type: "s") == nil)
    }

    /// logind's `PrepareForSleep`: `false` when the computer woke up.
    @Test func wakingUpIsTheEndOfTheSleep() throws {
        let awake = try #require(Self.tuple([g_variant_new_boolean(0)]))
        let asleep = try #require(Self.tuple([g_variant_new_boolean(1)]))
        let other = try #require(Self.tuple([g_variant_new_string("x")]))
        defer { [awake, asleep, other].forEach { g_variant_unref($0) } }
        #expect(LinuxSleepWatch.wokeUp(awake))
        #expect(!LinuxSleepWatch.wokeUp(asleep) && !LinuxSleepWatch.wokeUp(other))
    }
}

/// The system in the saved log's diagnostic information.
struct LinuxDiagnosticsTests {
    @Test @MainActor func readsTheSystemsName() {
        let release = AppModel.osRelease("NAME=\"Ubuntu\"\nPRETTY_NAME=\"Ubuntu 24.04.5 LTS\"\nID=ubuntu\n# comment\n")
        #expect(release["PRETTY_NAME"] == "Ubuntu 24.04.5 LTS" && release["ID"] == "ubuntu" && release.count == 3)
        #expect(AppModel.osRelease("").isEmpty && AppModel.osRelease(nil).isEmpty)
    }
}

extension LinuxDiagnosticsTests {
    @Test @MainActor func saysWhereTheModuleComesFrom() {
        #expect(AppModel.moduleOrigin(.installedBySystem) == "installed by the system")
        #expect(AppModel.moduleOrigin(.unsigned) == "not installed by the system")
        #expect(AppModel.moduleOrigin(nil) == "not checked")
    }
}
