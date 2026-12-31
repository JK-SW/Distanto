internal import CAdw
internal import CPCSC
import DistantoKit
import Foundation

/// The anonymous diagnostic information of the saved log on Linux (`DiagnosticReport`; the shared
/// sections come from DistantoKit): the app, the system and its desktop, the readers, the network.
extension AppModel {
    /// - Parameter readers: `readerNames()`, read off the main thread (pcscd may be slow to answer).
    func linuxDiagnosticReport(at date: Date = .now, readers: [String]?) -> DiagnosticReport {
        DiagnosticReport(sections: [
            Self.appSection(at: date), Self.systemSection(),
            cardSection(
                readers: Self.describe(readers: readers),
                signature: { _, checked in Self.moduleOrigin(checked) }, key: \.keyDescription),
            connectionSection(), settingsSection(), .init("Updates", [("Updates", "through the system's packages")]),
            lastConnectionSection(), Self.networkSection(),
        ])
    }

    static func describe(readers: [String]?) -> String {
        readers.map { $0.isEmpty ? "none" : $0.joined(separator: "; ") } ?? "?"
    }

    /// Linux has no signatures of modules: installed by the system's packages, or not (then the
    /// user approved it).
    static func moduleOrigin(_ checked: ModuleSignature?) -> String {
        switch checked {
        case .installedBySystem: signatureKind(checked)
        case nil: "not checked"
        default: "not installed by the system"
        }
    }

    private static func appSection(at date: Date) -> DiagnosticReport.Section {
        .init(
            "Distanto",
            [("Version", LinuxPaths.version), ("Language", Texts.language), ("Created", DiagnosticReport.time(date))])
    }

    private static func systemSection() -> DiagnosticReport.Section {
        let environment = ProcessInfo.processInfo.environment
        var name = utsname()
        uname(&name)
        let kernel = withUnsafeBytes(of: name.release) { String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8) ?? "?" }
        let machine = withUnsafeBytes(of: name.machine) { String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8) ?? "?" }
        let desktop = [environment["XDG_CURRENT_DESKTOP"], environment["XDG_SESSION_TYPE"]].compactMap(\.self)
        return .init(
            "Linux",
            [
                ("System", osRelease()["PRETTY_NAME"] ?? "?"),
                ("Kernel", "\(kernel) \(machine)"),
                ("Desktop", desktop.isEmpty ? "?" : desktop.joined(separator: ", ")),
                ("GTK", "\(gtk_get_major_version()).\(gtk_get_minor_version()).\(gtk_get_micro_version())"),
                ("libadwaita", "\(adw_get_major_version()).\(adw_get_minor_version()).\(adw_get_micro_version())"),
                ("Memory", "\(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB"),
            ])
    }

    /// `/etc/os-release` (`NAME="Ubuntu"` lines).
    static func osRelease(_ text: String? = try? String(contentsOfFile: "/etc/os-release", encoding: .utf8))
        -> [String: String]
    {
        var values: [String: String] = [:]
        for line in (text ?? "").split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            values[parts[0]] = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return values
    }

    /// The readers pcsc-lite lists now; `nil` when pcscd does not answer.
    nonisolated static func readerNames() -> [String]? {
        var context: SCARDCONTEXT = 0
        guard SCardEstablishContext(DWORD(SCARD_SCOPE_USER), nil, nil, &context) == SCARD_S_SUCCESS else { return nil }
        defer { SCardReleaseContext(context) }
        var length: DWORD = 0
        let sized = SCardListReaders(context, nil, nil, &length)
        if sized == SCARD_E_NO_READERS_AVAILABLE { return [] }
        guard sized == SCARD_S_SUCCESS else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(length))
        guard SCardListReaders(context, nil, &buffer, &length) == SCARD_S_SUCCESS else { return nil }
        return buffer.split(separator: 0).compactMap {
            String(bytes: $0.map { UInt8(bitPattern: $0) }, encoding: .utf8)
        }
    }

    private static func networkSection() -> DiagnosticReport.Section {
        let connectivity: String =
            switch g_network_monitor_get_connectivity(g_network_monitor_get_default()) {
            case G_NETWORK_CONNECTIVITY_FULL: "full"
            case G_NETWORK_CONNECTIVITY_PORTAL: "behind a sign-in portal"
            case G_NETWORK_CONNECTIVITY_LIMITED: "limited"
            default: "local only"
            }
        let routes = (try? String(contentsOfFile: "/proc/net/route", encoding: .utf8)) ?? ""
        let routes6 = (try? String(contentsOfFile: "/proc/net/ipv6_route", encoding: .utf8)) ?? ""
        let ipv4 = !LinuxNetworkWatch.defaultRouters(routes).isEmpty
        let ipv6 = !LinuxNetworkWatch.defaultIPv6Routers(routes6).isEmpty
        let interfaces = LinuxNetworkWatch.interfaces()
        return .init(
            "Network",
            [
                ("Status", connectivity),
                ("In use", interfaces.isEmpty ? "-" : interfaces.joined(separator: ", ")),
                ("IPv4 / IPv6", "\(DiagnosticReport.yesNo(ipv4)) / \(DiagnosticReport.yesNo(ipv6))"),
            ])
    }
}
