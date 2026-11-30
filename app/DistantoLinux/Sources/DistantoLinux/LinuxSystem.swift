internal import CAdw
import DistantoKit
import Foundation

// What the system tells the app (as macOS does through NWPathMonitor, NSWorkspace and
// ProcessInfo activities): network changes, waking up, and keeping the computer awake.

/// D-Bus signals for the main actor, kept for the lifetime of the process (`LinuxPINMessages`,
/// logind's sleep).
enum DBusSignals {
    /// What a signal carries: its member and its parameters (valid during the call only).
    typealias Receive = @MainActor (_ member: String, _ parameters: OpaquePointer?) -> Void

    private final class Subscriber {
        let receive: Receive
        init(_ receive: @escaping Receive) { self.receive = receive }
    }

    /// Which signals: those of `interface` on `path` (one `member`, or all for `nil`), sent by
    /// `sender` (`nil`: anyone on the bus could send them).
    struct Match {
        var sender: String?
        var interface: String
        var member: String?
        var path: String
    }

    /// - Returns: whether the bus was there.
    @MainActor @discardableResult
    static func subscribe(bus type: GBusType, _ match: Match, _ receive: @escaping Receive) -> Bool {
        guard let bus = g_bus_get_sync(type, nil, nil) else { return false }
        let subscriber = Unmanaged.passRetained(Subscriber(receive)).toOpaque()
        // Delivered in the main loop of the thread that subscribed: the main thread.
        _ = g_dbus_connection_signal_subscribe(
            bus, match.sender, match.interface, match.member, match.path, nil, G_DBUS_SIGNAL_FLAGS_NONE,
            { _, _, _, _, member, parameters, data in
                guard let member, let data else { return }
                let name = String(cString: member)
                let (address, arguments) = (Int(bitPattern: data), Int(bitPattern: parameters))
                MainActor.assumeIsolated {
                    guard let data = UnsafeMutableRawPointer(bitPattern: address) else { return }
                    Unmanaged<Subscriber>.fromOpaque(data).takeUnretainedValue()
                        .receive(name, OpaquePointer(bitPattern: arguments))
                }
            }, subscriber, nil)
        return true
    }

    /// The only argument of a signal, if it has that type (`"s"`, `"b"`).
    static func onlyArgument(_ parameters: OpaquePointer?, type: String) -> OpaquePointer? {
        guard let parameters, g_variant_n_children(parameters) == 1,
            let child = g_variant_get_child_value(parameters, 0)
        else { return nil }
        guard String(cString: g_variant_get_type_string(child)) == type else {
            g_variant_unref(child)
            return nil
        }
        return child  // the caller unrefs it
    }
}

/// The network as the app compares it (`AppPlatform.watchNetwork`): a new signature means the
/// network changed (the gateway is checked again, the card's root CA looked up again).
@MainActor
final class LinuxNetworkWatch {
    /// The process's monitor (never freed) and this watch's handler of its signal.
    private let monitor = g_network_monitor_get_default()
    private var handler: gulong = 0

    init(report: @escaping @MainActor (String) -> Void) {
        let monitor = monitor
        handler = on(
            UnsafeMutablePointer<GObject>(monitor), "network-changed",
            with: { _ in
                report(Self.signature(monitor: monitor))
            })
        // The network at start; not once the watch is gone (as on macOS).
        DispatchQueue.main.async { [weak self] in
            if self != nil { report(Self.signature(monitor: monitor)) }
        }
    }

    isolated deinit {
        if handler != 0 { g_signal_handler_disconnect(UnsafeMutableRawPointer(monitor), handler) }
    }

    /// As on macOS: whether it is connected, the interfaces in use and the routers (not the
    /// addresses: IPv6 privacy addresses change by themselves).
    nonisolated static func signature(monitor: OpaquePointer?) -> String {
        let connectivity = monitor.map { g_network_monitor_get_connectivity($0).rawValue } ?? 0
        let routes =
            ((try? String(contentsOfFile: "/proc/net/route", encoding: .utf8)).map(defaultRouters) ?? [])
            + ((try? String(contentsOfFile: "/proc/net/ipv6_route", encoding: .utf8)).map(defaultIPv6Routers) ?? [])
        return "\(connectivity) \(interfaces().joined(separator: ",")) \(routes.joined(separator: ","))"
    }

    /// The interfaces that are up with an address (not the loopback).
    nonisolated static func interfaces() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(first) }
        var names = Set<String>()
        var next: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = next?.pointee {
            next = entry.ifa_next
            let flags = Int32(bitPattern: entry.ifa_flags)
            guard flags & Int32(IFF_UP) != 0, flags & Int32(IFF_LOOPBACK) == 0,
                let address = entry.ifa_addr,
                address.pointee.sa_family == sa_family_t(AF_INET) || address.pointee.sa_family == sa_family_t(AF_INET6)
            else { continue }
            names.insert(String(cString: entry.ifa_name))
        }
        return names.sorted()
    }

    /// The IPv6 default routes' routers (`/proc/net/ipv6_route`: destination, its prefix length,
    /// source, its prefix length, next hop, metric, references, use, flags, interface; hex).
    nonisolated static func defaultIPv6Routers(_ table: String) -> [String] {
        let none = String(repeating: "0", count: 32)
        return table.split(separator: "\n").compactMap { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 10, fields[0] == none, fields[1] == "00", fields[4].count == 32,
                fields[4] != none
            else { return nil }
            // In groups of four hex digits, as an IPv6 address is written (not shortened: only compared).
            let hop = stride(from: 0, to: 32, by: 4).map { start in
                let from = fields[4].index(fields[4].startIndex, offsetBy: start)
                return String(fields[4][from..<fields[4].index(from, offsetBy: 4)])
            }
            return "\(fields[9]) \(hop.joined(separator: ":"))"
        }.sorted()
    }

    /// The IPv4 default routes' routers (`/proc/net/route`: interface, destination and gateway in hex).
    nonisolated static func defaultRouters(_ table: String) -> [String] {
        table.split(separator: "\n").dropFirst().compactMap { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count > 2, fields[1] == "00000000", let gateway = UInt32(fields[2], radix: 16) else {
                return nil
            }
            // Little-endian bytes in the table: the first is the first number of the address.
            let bytes = (0..<4).map { String(gateway >> (8 * $0) & 0xFF) }
            return "\(fields[0]) \(bytes.joined(separator: "."))"
        }.sorted()
    }
}

/// The computer woke up (logind's `PrepareForSleep(false)` on the system bus): the card's
/// middleware may need a moment, the card is checked again (`CardEvent.wokeUp`).
enum LinuxSleepWatch {
    @MainActor
    static func watch(report: @escaping @MainActor @Sendable (CardEvent) -> Void, logger: AppLogger) {
        let logind = DBusSignals.Match(
            sender: "org.freedesktop.login1", interface: "org.freedesktop.login1.Manager", member: "PrepareForSleep",
            path: "/org/freedesktop/login1")
        let subscribed = DBusSignals.subscribe(bus: G_BUS_TYPE_SYSTEM, logind) { _, parameters in
            if wokeUp(parameters) {
                logger.info("Woke up")
                report(.wokeUp)
            }
        }
        if !subscribed { logger.error("No system bus: waking up is not noticed") }
    }

    /// `PrepareForSleep(false)`: the sleep is over (`true`: it is about to begin).
    static func wokeUp(_ parameters: OpaquePointer?) -> Bool {
        guard let argument = DBusSignals.onlyArgument(parameters, type: "b") else { return false }
        defer { g_variant_unref(argument) }
        return g_variant_get_boolean(argument) == 0
    }
}

extension SessionPlatform {
    /// Keeps the computer from suspending while connected (`SessionOptions`), through GTK (the
    /// desktop portal or the session manager); `nil` when the desktop does not allow it.
    @MainActor static func preventSuspend() -> (@MainActor @Sendable () -> Void)? {
        guard let application = g_application_get_default() else { return nil }
        let cookie = gtk_application_inhibit(
            cast(application), nil, GTK_APPLICATION_INHIBIT_SUSPEND, SessionOptions.preventSleepReason.translated())
        guard cookie != 0 else { return nil }
        let address = Int(bitPattern: application)
        return {
            gtk_application_uninhibit(UnsafeMutablePointer(bitPattern: address), cookie)
        }
    }
}
