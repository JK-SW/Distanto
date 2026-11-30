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
        subscribe(member: nil) { member, session in
            if let event = event(signal: member) { observer(event, session) }
        }
    }

    /// The dialog of `session` closes when the app asks for it.
    @MainActor
    static func onClose(session: String, _ action: @escaping @MainActor () -> Void) {
        // Compared as session IDs, not as text (the same ID may come in another case).
        subscribe(member: closeSignal) { _, sender in
            if PINDialogMessages.sessionID(in: [PINDialogMessages.sessionVariable: sender ?? ""]) == session {
                action()
            }
        }
    }

    /// The signals of the interface (any sender on the session bus: the dialog runs as the user too),
    /// with the session ID they carry.
    @MainActor
    private static func subscribe(member: String?, _ receive: @escaping @MainActor (String, String?) -> Void) {
        let match = DBusSignals.Match(sender: nil, interface: interface, member: member, path: path)
        DBusSignals.subscribe(bus: G_BUS_TYPE_SESSION, match) { name, parameters in
            var session: String?
            if let argument = DBusSignals.onlyArgument(parameters, type: "s") {
                session = String(cString: g_variant_get_string(argument, nil))
                g_variant_unref(argument)
            }
            receive(name, session)
        }
    }
}
