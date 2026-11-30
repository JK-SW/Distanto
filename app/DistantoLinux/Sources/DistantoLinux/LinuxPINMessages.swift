internal import CAdw
import DistantoKit
import Foundation

/// The messages between the app and the PIN dialog (its own process) as D-Bus signals on the
/// session bus, as macOS posts distributed notifications (`PINDialogMessages`): what happens to
/// the dialog, and the app asking it to close. Each signal carries only the connection's session
/// ID (no PIN, nothing about the card).
enum LinuxPINMessages {
    static let path = "/io/github/jk_sw/Distanto/PINDialog"
    static let interface = "io.github.jk_sw.Distanto.PINDialog"
    static let closeSignal = "Close"

    /// The signal of an event (D-Bus member names: letters, no dots).
    static func signal(_ event: PINDialogEvent) -> String {
        switch event {
        case .shown: "Shown"
        case .submitted: "Submitted"
        case .cancelled: "Cancelled"
        case .timedOut: "TimedOut"
        }
    }

    static func event(signal: String) -> PINDialogEvent? {
        PINDialogEvent.allCases.first { Self.signal($0) == signal }
    }

    /// The dialog tells the app what happened to it.
    static func post(_ event: PINDialogEvent, session: String?) {
        emit(signal(event), session: session ?? "")
    }

    /// The app closes the dialog of the connection `session`, if it shows one.
    static func close(session: String) {
        emit(closeSignal, session: session)
    }

    private static func emit(_ member: String, session: String) {
        guard let bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nil, nil) else { return }
        defer { g_object_unref(UnsafeMutableRawPointer(bus)) }
        var argument: OpaquePointer? = g_variant_new_string(session)
        let parameters = g_variant_new_tuple(&argument, 1)
        g_dbus_connection_emit_signal(bus, nil, path, interface, member, parameters, nil)
        g_dbus_connection_flush_sync(bus, nil, nil)  // the dialog ends right after (`_exit`)
    }

    /// The app learns what happens to the dialogs (`SessionPlatform.observePINDialogs`).
    @MainActor
    static func observe(_ observer: @escaping PINDialogObserver) {
        subscribe(member: nil, session: nil) { member, session in
            if let event = event(signal: member) { observer(event, session) }
        }
    }

    /// The dialog of `session` closes when the app asks for it.
    @MainActor
    static func onClose(session: String, _ action: @escaping @MainActor () -> Void) {
        // Compared as session IDs, not as text (the same ID may come in another case).
        subscribe(member: closeSignal, session: nil) { _, sender in
            if PINDialogMessages.sessionID(in: [PINDialogMessages.sessionVariable: sender ?? ""]) == session {
                action()
            }
        }
    }

    /// Kept for the lifetime of the process (the subscription is never removed).
    private final class Subscriber {
        let receive: @MainActor (String, String?) -> Void
        init(_ receive: @escaping @MainActor (String, String?) -> Void) { self.receive = receive }
    }

    @MainActor
    private static func subscribe(
        member: String?, session: String?, _ receive: @escaping @MainActor (String, String?) -> Void
    ) {
        guard let bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nil, nil) else { return }
        let subscriber = Unmanaged.passRetained(Subscriber(receive)).toOpaque()
        // Delivered in the main loop of the thread that subscribed: the main thread.
        _ = g_dbus_connection_signal_subscribe(
            bus, nil, interface, member, path, session, G_DBUS_SIGNAL_FLAGS_NONE,
            { _, _, _, _, member, parameters, data in
                guard let member, let data else { return }
                let name = String(cString: member)
                var session: String?
                if let parameters, g_variant_n_children(parameters) == 1,
                    let child = g_variant_get_child_value(parameters, 0)
                {
                    if String(cString: g_variant_get_type_string(child)) == "s" {
                        session = String(cString: g_variant_get_string(child, nil))
                    }
                    g_variant_unref(child)
                }
                let address = Int(bitPattern: data)
                MainActor.assumeIsolated {
                    guard let data = UnsafeMutableRawPointer(bitPattern: address) else { return }
                    Unmanaged<Subscriber>.fromOpaque(data).takeUnretainedValue().receive(name, session)
                }
            }, subscriber, nil)
    }
}
