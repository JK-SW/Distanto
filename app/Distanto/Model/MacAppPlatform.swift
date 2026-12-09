import AppKit
import DistantoKit
import Foundation
import Network

extension AppPlatform {
    /// The app on macOS: the bundled client, the standard preferences, AppKit's displays, the
    /// browser through NSWorkspace and the network through NWPathMonitor.
    static var mac: AppPlatform {
        #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            // Screenshots and UI tests use example addresses that never answer.
            let skipsGatewayCheck =
                environment["DISTANTO_DEMO_CARD"] != nil || environment["DISTANTO_NO_GATEWAY_CHECK"] != nil
            // To see where Kerberos (NLA) waits: `DISTANTO_KRB5_TRACE=<file>` (MIT krb5 trace with times;
            // principals and hosts, no PIN).
            let trace = environment["DISTANTO_KRB5_TRACE"].flatMap { $0.isEmpty ? nil : ["KRB5_TRACE": $0] } ?? [:]
        #else
            let skipsGatewayCheck = false
            let trace: [String: String] = [:]
        #endif
        let app = Bundle.main.bundleURL
        var platform = AppPlatform(
            session: .mac, cards: .mac, profiles: try? .standard(), securityMemory: .standard(),
            clientConfig: try? .standard(), defaults: .standard, preferencesDomain: Bundle.main.bundleIdentifier ?? "",
            client: FreeRDPCommand.client(in: app), kerberosPlugins: FreeRDPCommand.kerberosPlugins(in: app),
            askPass: { PINPrompt.command(module: $0) }, screen: { ScreenMetrics.current },
            displays: { ConnectedDisplay.current },
            newConnectionName: { ConnectionList.newConnectionName.translated() },
            titleBarControls: { AppModel.titleBarControls }, disconnectQuestion: { AppModel.disconnectQuestion },
            probeGateway: { await GatewayReachability.probe($0) }, findRootCA: { await PKINITAnchor.root(of: $0) },
            open: { NSWorkspace.shared.open($0) }, watchNetwork: { MacNetworkWatch(report: $0) },
            skipsGatewayCheck: skipsGatewayCheck, clientDebugEnvironment: trace, logger: .unified(category: "app"))
        platform.useSmokeTestIfAsked()
        return platform
    }
}

/// Reports network changes (Wi-Fi off, cable plugged in, VPN, another Wi-Fi network – its router
/// differs) while the model exists; the diagnostics read the current path from it.
@MainActor
final class MacNetworkWatch {
    let monitor = NWPathMonitor()

    init(report: @escaping @MainActor (String) -> Void) {
        monitor.pathUpdateHandler = { path in
            let interfaces = path.availableInterfaces.map(\.name).sorted().joined(separator: ",")
            let routers = path.gateways.map { "\($0)" }.sorted().joined(separator: ",")
            let signature = "\(path.status) \(interfaces) \(routers)"
            Task { @MainActor in report(signature) }
        }
        monitor.start(queue: .main)
    }

    deinit {
        monitor.cancel()
    }
}

/// Texts the client shows, in the user's language.
extension AppModel {
    /// The controls in the remote desktop window's title bar.
    static var titleBarControls: TitleBarControls { TitleBarControls { $0.translated() } }

    /// What the remote desktop window asks when it is closed (Distanto → Settings can turn it off).
    static var disconnectQuestion: DisconnectQuestion { DisconnectQuestion { $0.translated() } }
}

extension ConnectedDisplay {
    /// The displays connected now, the main one first.
    @MainActor static var current: [ConnectedDisplay] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            let id = number.uint32Value
            let key =
                CGDisplayIsBuiltin(id) != 0
                ? Self.builtInKey
                : Self.key(
                    vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                    serial: CGDisplaySerialNumber(id))
            return ConnectedDisplay(name: screen.localizedName, id: String(id), key: key)
        }
    }
}

extension ScreenMetrics {
    /// The display with Distanto's main window (the window opens there; otherwise the key window's, or the
    /// main display): not another window of the app (log, settings) that happens to be key.
    @MainActor static var current: ScreenMetrics? {
        let main = NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }
        guard let screen = main?.screen ?? NSApp.keyWindow?.screen ?? NSScreen.main else { return nil }
        let frame = screen.visibleFrame
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return ScreenMetrics(
            visibleSize: .init(width: Int(frame.width), height: Int(frame.height)), scale: screen.backingScaleFactor,
            displayID: number.map { String($0.uint32Value) })
    }
}
