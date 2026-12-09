internal import CAdw
import DistantoKit
import Foundation

// What the shared app state needs on Linux (the system's side: `LinuxSystem`).

extension AppPlatform {
    @MainActor static var linux: AppPlatform {
        let executable = URL(filePath: "/proc/self/exe").resolvingSymlinksInPath()
        let helper = LinuxPaths.helper(executable: executable)
        #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            // Screenshots use example addresses that never answer.
            let skipsGatewayCheck =
                environment["DISTANTO_DEMO_CARD"] != nil || environment["DISTANTO_NO_GATEWAY_CHECK"] != nil
                || environment["DISTANTO_SCREENSHOT"] != nil
        #else
            let skipsGatewayCheck = false
        #endif
        var platform = AppPlatform(
            session: .linux, cards: .linux(executable: executable), profiles: try? .standard(),
            securityMemory: .standard(user: LinuxPaths.preferences), clientConfig: try? .standard(),
            defaults: LinuxPaths.preferences,
            preferencesDomain: LinuxPaths.applicationID,
            client: FreeRDPCommand.LinuxHelper.client(in: helper),
            kerberosPlugins: FreeRDPCommand.LinuxHelper.kerberosPlugins(in: helper),
            askPass: { module in
                AskPassCommand(
                    executable: executable, arguments: [LinuxPaths.askPassArgument, PINWindow.moduleArgument, module])
            },
            screen: { ScreenMetrics.linux() }, displays: { ConnectedDisplay.linuxCurrent },
            newConnectionName: { ConnectionList.newConnectionName.translated() },
            titleBarControls: { TitleBarControls(locale: Texts.locale) { $0.translated() } },
            disconnectQuestion: { DisconnectQuestion { $0.translated() } },
            probeGateway: { await GatewayReachability.probe($0) }, findRootCA: { await PKINITAnchor.root(of: $0) },
            open: { WebLink.open($0) },
            watchNetwork: { LinuxNetworkWatch(report: $0) }, skipsGatewayCheck: skipsGatewayCheck,
            logger: .standardError(category: "app"))
        platform.useSmokeTestIfAsked()
        // A build from the sources ("development") never checks.
        platform.newVersions = (LinuxPaths.version, { await NewVersionCheck.download() })
        return platform
    }
}

extension SessionPlatform {
    /// The PIN dialog's messages over D-Bus (`LinuxPINMessages`); the computer kept awake through
    /// GTK (`preventSuspend`).
    @MainActor static var linux: SessionPlatform {
        SessionPlatform(
            preventSleep: { preventSuspend() }, observePINDialogs: { LinuxPINMessages.observe($0) },
            closePINDialog: { LinuxPINMessages.close(session: $0) }, logger: .standardError(category: "session"))
    }
}

extension CardPlatform {
    /// The readers through pcsc-lite (`LinuxCardWatch`); the certificates are read by the card check
    /// through the PKCS#11 module (no system store lists them, as CryptoTokenKit does on macOS).
    /// Waking up (logind) checks the cards again.
    @MainActor static func linux(executable: URL) -> CardPlatform {
        #if DEBUG
            let demoCard = DemoCard(environment: ProcessInfo.processInfo.environment)
        #else
            let demoCard: DemoCard? = nil
        #endif
        let logger = AppLogger.standardError(category: "card")
        return CardPlatform(
            readCertificates: { [] },
            watch: { report in
                LinuxSleepWatch.watch(report: report, logger: logger)
                return LinuxCardWatch(logger: logger, report: report)
            },
            checkExecutable: executable, logger: logger, demoCard: demoCard,
            certificatesFromCheck: { $0.cardCertificates(logger: logger) }, checkTimeout: PKCS11CardReading.readTimeout)
    }
}

extension AppLogger {
    /// To standard error, which the desktop session's journal keeps (`journalctl --user`); the
    /// private values are left out or hashed before (`LogLine`). Errors always; the other messages,
    /// which macOS does not keep by default either, only with `DISTANTO_LOG=info` (or in debug builds).
    static func standardError(category: String) -> AppLogger {
        let info = LinuxLog.writesInfo(environment: ProcessInfo.processInfo.environment)
        return AppLogger { level, message in
            guard level == .error || info else { return }
            // Closed (journald restarted, a terminal): the line is lost, the app keeps running (SIGPIPE ignored).
            let line = LinuxLog.line(category: category, level: level, message)
            try? FileHandle.standardError.write(contentsOf: Data(line.utf8))
        }
    }
}

enum LinuxLog {
    static let variable = "DISTANTO_LOG"

    static func writesInfo(environment: [String: String]) -> Bool {
        #if DEBUG
            true
        #else
            environment[variable] == "info"
        #endif
    }

    static func line(category: String, level: AppLogger.Level, _ message: LogLine) -> String {
        "distanto[\(category)] \(level == .error ? "error" : "info"): \(message.rendered())\n"
    }
}

enum LinuxPaths {
    /// The desktop's ID of the app (also of its menu entry and icon: `DesktopFiles`).
    static let applicationID = DesktopFiles.linuxApplicationID
    static let askPassArgument = "--askpass"
    /// `distanto --version` prints the version and ends (`scripts/stage-linux.sh` checks the
    /// installed tree with it).
    static let versionArgument = "--version"

    /// The version the package installed (`share/distanto/version` next to the program, written by
    /// `scripts/stage-linux.sh` from `VERSION`); "development" for a build from the sources.
    static let version = version(executable: URL(filePath: "/proc/self/exe").resolvingSymlinksInPath())

    static func version(executable: URL) -> String {
        let file = executable.deletingLastPathComponent().appending(path: "../share/distanto/version")
        let text = (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.flatMap { $0.isEmpty ? nil : $0 } ?? "development"
    }

    /// The app's preferences (`~/.config/io.github.jk_sw.Distanto.plist`). Not `UserDefaults.standard`:
    /// on Linux its domain is the program's name, while the app reads some values from the domain
    /// of its ID only (`ModuleApprovals`). Saved by `savePreferences`: Foundation here does not.
    /// (Thread safe: Foundation only does not mark it Sendable here.)
    nonisolated(unsafe) static let preferences = UserDefaults(suiteName: applicationID) ?? .standard

    /// Writes changed preferences (CoreFoundation writes only when something changed): every second
    /// (an approval or a remembered setting is not lost when the app crashes) and when it ends
    /// (`main.swift`).
    @discardableResult
    static func savePreferences() -> Bool {
        preferences.synchronize()
    }

    /// The bundled RDP client (`scripts/assemble-helper.sh`): next to the app when installed
    /// (`lib/distanto`), or (debug builds) the directory in `DISTANTO_HELPER`, e.g. `build/helper`.
    static func helper(executable: URL) -> URL {
        #if DEBUG
            if let path = ProcessInfo.processInfo.environment["DISTANTO_HELPER"] {
                return URL(filePath: path, directoryHint: .isDirectory)
            }
        #endif
        return executable.deletingLastPathComponent().appending(path: "../lib/distanto", directoryHint: .isDirectory)
    }
}
