import DistantoKit
import Foundation
import Testing

/// Runs against the assembled FreeRDP helper when `DISTANTO_HELPER` points to its directory
/// (`build/helper`, set by scripts/test.sh); skipped otherwise.
struct HelperIntegrationTests {
    static let helper = ProcessInfo.processInfo.environment["DISTANTO_HELPER"].map { URL(filePath: $0) }

    /// The parser depends on these texts; a FreeRDP update must not remove them.
    @Test(.enabled(if: helper != nil), arguments: SessionLogParser.logMarkers)
    func clientContainsLogMarker(_ marker: String) throws {
        #expect(try Self.clientContains(marker), "FreeRDP no longer logs '\(marker)'")
    }

    /// The log window's view of the log depends on these texts (`ConnectionLog`).
    @Test(.enabled(if: helper != nil), arguments: ConnectionLog.logMarkers)
    func clientContainsConnectionLogMarker(_ marker: String) throws {
        #expect(try Self.clientContains(marker), "FreeRDP no longer logs '\(marker)'")
    }

    /// Distanto reacts to these lines of the title bar's controls (`TitleBarControls`).
    @Test(.enabled(if: helper != nil), arguments: TitleBarControls.logMarkers)
    func clientContainsTitleBarMarker(_ marker: String) throws {
        #expect(try Self.clientContains(marker), "FreeRDP no longer logs '\(marker)'")
    }

    /// Distanto brings the window forward the user asked for in a remote desktop (patch 0037).
    @Test(
        .enabled(if: helper != nil),
        arguments: DesktopSwitcher.logMarkers + ["FREERDP_TITLEBAR_APP", "FREERDP_TITLEBAR_RECONNECTING"])
    func clientContainsDesktopSwitcherMarker(_ marker: String) throws {
        #expect(try Self.clientContains(marker), "FreeRDP lacks '\(marker)'")
    }

    /// Texts of patches that cannot be tested without a session: their loss (e.g. a FreeRDP update
    /// that no longer applies them) must not go unnoticed.
    @Test(
        .enabled(if: helper != nil),
        arguments: [
            "NSApplicationDidBecomeActiveNotification",  // 0008: restores a minimized window
            "desktop scale when connecting",  // 0009: the session log shows the sign-in scale
            "monitor attributes sent when connecting",  // 0009: the scale of each monitor
            "the user name is the UPN of the certificate",  // 0010: the sign-in screen offers the UPN
            "its release did not arrive",  // 0014: a stuck Windows key (Cmd) would lock the session
            "connected: releasing the modifier keys",  // 0014: keys a disconnected session kept
            "signed in: releasing the modifier keys",  // 0014: the same once the session is back
            "released the modifier keys before disconnecting",  // 0014: Cmd+Q leaves no Windows key
            "points at the top left out (notch)",  // 0021: full screen below the notch, taskbar visible
            "opening on the chosen display",  // 0022 (text 0033): full screen or the window on the chosen display
            "FREERDP_TITLEBAR_SCALE",  // 0023: the controls in the title bar
            "trusting its certificate on first use (fingerprint",  // 0027: no "host key changed" at first
            "has no interface, skipped",  // 0028: no crash when a channel has no interface
            "desktop scale request",  // 0031: desktop scale shortcuts
            "ending the transaction left open",  // 0032: disconnecting never waits for the card
            "FREERDP_PIN_GUARD",  // 0039: a changed PIN is offered by one connection only
            "not found among",  // 0040: the PIN goes only to the card with the chosen certificate
            "usable area of its display",  // 0033: the window in pixels on macOS too (not twice as large)
        ])
    func clientContainsPatch(_ text: String) throws {
        #expect(try Self.clientContains(text), "the client lacks the patch with '\(text)'")
    }

    #if os(macOS)
        /// Patch 0034: a card that stopped answering while the Mac slept is reset when reconnecting.
        @Test(.enabled(if: helper != nil))
        func clientResetsAMuteCard() throws {
            #expect(try Self.clientContains("does not answer, resetting it"))
        }
    #endif

    /// Without a working sound output the client connects without sound (`FreeRDPCommand.soundArgument`
    /// names none on Linux): the "fake" output must be built in.
    @Test(.enabled(if: helper != nil))
    func clientCanConnectWithoutSound() throws {
        #expect(try Self.clientContains("fake_freerdp_rdpsnd_client_subsystem_entry"))
    }

    private static func clientContains(_ text: String) throws -> Bool {
        let directory = try #require(helper)
        let binaries =
            [directory.appending(path: FreeRDPCommand.bundledClientPath)]
            + (try FileManager.default.contentsOfDirectory(
                at: directory.appending(path: "Frameworks"), includingPropertiesForKeys: nil))
        let needle = Data(text.utf8)
        return try binaries.contains { try Data(contentsOf: $0).range(of: needle) != nil }
    }

    /// Every option Distanto passes must be accepted by the client's command line parser.
    @Test(
        .enabled(if: helper != nil),
        arguments: [
            DisplaySettings(mode: .window), .init(mode: .fullScreen), .init(mode: .allDisplays),
            .init(mode: .allDisplays, scale: 150),
        ])
    func clientAcceptsGeneratedArguments(_ display: DisplaySettings) throws {
        let directory = try #require(Self.helper)
        let config = FreeRDPClientConfig(directory: FileManager.default.temporaryDirectory.appending(path: "cg-it"))
        let profile = ConnectionProfile(
            name: "x", computer: try HostAddress(parsing: "127.0.0.1:1"),
            gateway: try HostAddress(parsing: "127.0.0.1:1"), display: display)
        let command = try FreeRDPCommand(
            executable: directory.appending(path: FreeRDPCommand.bundledClientPath), profile: profile,
            pkcs11Module: "/nonexistent/module.dylib", config: config,
            screen: ScreenMetrics(visibleSize: .init(width: 1440, height: 900), scale: 2),
            smartCardReader: "Example USB Reader 0")

        let process = Process()
        process.executableURL = command.executable
        // /help-like check: parse everything, then stop before connecting.
        process.arguments = command.arguments + ["/buildconfig"]
        process.environment = command.environment.merging(["HOME": NSHomeDirectory()]) { $1 }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(bytes: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()
        #expect(process.terminationStatus == 0, "client rejected the arguments: \(output.suffix(800))")
        #expect(output.contains("Build configuration"))
    }
}
