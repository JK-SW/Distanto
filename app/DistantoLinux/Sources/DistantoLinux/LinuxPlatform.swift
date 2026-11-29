internal import CAdw
import DistantoKit
import Foundation

// What the shared app state needs on Linux. This first version shows the connections and the
// state; what connecting needs (the card through PC/SC, the PIN dialog, the gateway check, keeping
// the computer awake, network changes) comes with the next steps, each where noted.

extension AppPlatform {
    @MainActor static var linux: AppPlatform {
        let executable = URL(filePath: "/proc/self/exe").resolvingSymlinksInPath()
        let helper = LinuxPaths.helper(executable: executable)
        return AppPlatform(
            session: .linux, cards: .linux(executable: executable), profiles: try? .standard(),
            securityMemory: .standard(), clientConfig: try? .standard(), defaults: .standard,
            preferencesDomain: LinuxPaths.applicationID,
            client: FreeRDPCommand.LinuxHelper.client(in: helper),
            kerberosPlugins: FreeRDPCommand.LinuxHelper.kerberosPlugins(in: helper),
            askPass: { AskPassCommand(executable: executable, arguments: [LinuxPaths.askPassArgument, $0]) },
            screen: { nil }, displays: { [] },
            newConnectionName: { ConnectionList.newConnectionName.translated() },
            titleBarControls: { TitleBarControls { $0.translated() } },
            disconnectQuestion: { DisconnectQuestion { $0.translated() } },
            // Next steps: the gateway's port, the card's root CA (the certificate's AIA).
            probeGateway: { _ in .reachable }, findRootCA: { _ in nil },
            open: { url in g_app_info_launch_default_for_uri(url.absoluteString, nil, nil) },
            watchNetwork: { _ in nil }, skipsGatewayCheck: true, logger: .standardError(category: "app"))
    }
}

extension SessionPlatform {
    /// Next steps: keeping the computer awake (the desktop portal's Inhibit), the PIN dialog's messages.
    @MainActor static var linux: SessionPlatform {
        SessionPlatform(
            preventSleep: { nil }, observePINDialogs: { _ in }, closePINDialog: { _ in },
            logger: .standardError(category: "session"))
    }
}

extension CardPlatform {
    /// Next step: the cards through PC/SC and the PKCS#11 module (no CryptoTokenKit on Linux).
    @MainActor static func linux(executable: URL) -> CardPlatform {
        #if DEBUG
            let demoCardHolder = ProcessInfo.processInfo.environment["DISTANTO_DEMO_CARD"]
        #else
            let demoCardHolder: String? = nil
        #endif
        return CardPlatform(
            readCertificates: { [] }, watch: { _ in nil }, checkExecutable: executable,
            logger: .standardError(category: "card"), demoCardHolder: demoCardHolder)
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
            FileHandle.standardError.write(Data(LinuxLog.line(category: category, level: level, message).utf8))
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
    /// The desktop's ID of the app (reverse DNS without the hyphen, which app IDs do not allow).
    static let applicationID = "io.github.jk_sw.Distanto"
    static let askPassArgument = "--askpass"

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
