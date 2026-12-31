internal import CAdw
import DistantoKit

// A thin layer over GTK's C API: GObject casts and signals are C macros Swift does not import.

typealias Widget = UnsafeMutablePointer<GtkWidget>

/// A GObject pointer as another type of the same object (GTK_WINDOW(), ADW_PREFERENCES_ROW(), …).
func cast<T, U>(_ pointer: UnsafeMutablePointer<U>?) -> UnsafeMutablePointer<T>? {
    UnsafeMutableRawPointer(pointer)?.assumingMemoryBound(to: T.self)
}

/// Final GObject types (AdwNavigationSplitView, …) are opaque structs, imported as OpaquePointer.
func cast<U>(_ pointer: UnsafeMutablePointer<U>?) -> OpaquePointer? {
    pointer.map { OpaquePointer($0) }
}

/// An opaque object as another opaque type (GtkSnapshot as GdkSnapshot).
func cast(_ pointer: OpaquePointer?) -> OpaquePointer? { pointer }

func widget(_ pointer: OpaquePointer?) -> Widget? {
    UnsafeMutableRawPointer(pointer)?.assumingMemoryBound(to: GtkWidget.self)
}

/// A Swift closure for a signal; kept alive until GTK lets go of the signal.
private final class SignalAction {
    let action: @MainActor (UnsafeMutableRawPointer?) -> Void
    init(_ action: @escaping @MainActor (UnsafeMutableRawPointer?) -> Void) { self.action = action }
}

private let releaseAction: GClosureNotify = { data, _ in
    data.map { Unmanaged<SignalAction>.fromOpaque($0).release() }
}

// GTK emits signals on the main thread. The pointers cross into the main actor as addresses.

/// Signals with the instance only (`clicked`).
private let simpleSignal: @convention(c) (gpointer?, gpointer?) -> Void = { _, data in
    let action = Int(bitPattern: data)
    MainActor.assumeIsolated { run(action, argument: 0) }
}

/// Signals with one argument (`row-selected`).
private let argumentSignal: @convention(c) (gpointer?, gpointer?, gpointer?) -> Void = { _, argument, data in
    let (action, argument) = (Int(bitPattern: data), Int(bitPattern: argument))
    MainActor.assumeIsolated { run(action, argument: argument) }
}

/// `items-changed` of a list (position, removed, added).
private typealias ItemsChanged = @convention(c) (gpointer?, guint, guint, guint, gpointer?) -> Void
private let itemsChangedSignal: ItemsChanged = { _, _, _, _, data in
    let action = Int(bitPattern: data)
    MainActor.assumeIsolated { run(action, argument: 0) }
}

/// Calls `action` when items of the list are added or removed; the value disconnects it.
@MainActor
func onItemsChanged(_ list: OpaquePointer?, _ action: @escaping @MainActor () -> Void) -> gulong {
    let box = Unmanaged.passRetained(SignalAction { _ in action() }).toOpaque()
    return g_signal_connect_data(
        UnsafeMutableRawPointer(list), "items-changed", unsafeBitCast(itemsChangedSignal, to: GCallback.self), box,
        releaseAction, GConnectFlags(rawValue: 0))
}

/// `pressed` of a click gesture (which click in a row, where).
private typealias Pressed = @convention(c) (gpointer?, gint, gdouble, gdouble, gpointer?) -> Void
private let doubleClickSignal: Pressed = { _, count, _, _, data in
    guard count == 2 else { return }
    let action = Int(bitPattern: data)
    MainActor.assumeIsolated { run(action, argument: 0) }
}

/// Calls `action` on a double click on the widget (its single clicks still work).
@MainActor
func onDoubleClick(_ widget: Widget?, _ action: @escaping @MainActor () -> Void) {
    let gesture = gtk_gesture_click_new()
    let box = Unmanaged.passRetained(SignalAction { _ in action() }).toOpaque()
    g_signal_connect_data(
        UnsafeMutableRawPointer(gesture), "pressed", unsafeBitCast(doubleClickSignal, to: GCallback.self), box,
        releaseAction, GConnectFlags(rawValue: 0))
    gtk_widget_add_controller(widget, gesture)
}

private final class PointAction {
    let action: @MainActor (Double, Double) -> Void
    init(_ action: @escaping @MainActor (Double, Double) -> Void) { self.action = action }
}

private let secondaryClickSignal: Pressed = { gesture, _, x, y, data in
    let (gesture, action) = (Int(bitPattern: gesture), Int(bitPattern: data))
    MainActor.assumeIsolated {
        guard let data = UnsafeMutableRawPointer(bitPattern: action) else { return }
        gtk_gesture_set_state(OpaquePointer(bitPattern: gesture), GTK_EVENT_SEQUENCE_CLAIMED)
        Unmanaged<PointAction>.fromOpaque(data).takeUnretainedValue().action(x, y)
    }
}

/// Calls `action` with where the widget was right-clicked.
@MainActor
func onSecondaryClick(_ widget: Widget?, _ action: @escaping @MainActor (Double, Double) -> Void) {
    let gesture = gtk_gesture_click_new()
    gtk_gesture_single_set_button(cast(gesture), guint(GDK_BUTTON_SECONDARY))
    g_signal_connect_data(
        UnsafeMutableRawPointer(gesture), "pressed", unsafeBitCast(secondaryClickSignal, to: GCallback.self),
        Unmanaged.passRetained(PointAction(action)).toOpaque(),
        { data, _ in data.map { Unmanaged<PointAction>.fromOpaque($0).release() } }, GConnectFlags(rawValue: 0))
    gtk_widget_add_controller(widget, gesture)
}

/// Calls `action` when the widget or something in it has the focus and the user presses the keys that
/// open a context menu (Menu, Shift+F10).
@MainActor
func onMenuKey(_ widget: Widget?, _ action: @escaping @MainActor () -> Void) {
    let callback: GtkShortcutFunc = { _, _, data in
        let action = Int(bitPattern: data)
        MainActor.assumeIsolated { run(action, argument: 0) }
        return 1
    }
    let shortcut = gtk_shortcut_new(
        gtk_shortcut_trigger_parse_string("Menu|<Shift>F10"),
        gtk_callback_action_new(
            callback, Unmanaged.passRetained(SignalAction { _ in action() }).toOpaque(),
            { data in data.map { Unmanaged<SignalAction>.fromOpaque($0).release() } }))
    let controller = gtk_shortcut_controller_new()
    gtk_shortcut_controller_add_shortcut(cast(controller), shortcut)
    gtk_widget_add_controller(widget, controller)
}

/// `close-request` of a window: whether it stays open.
private typealias CloseRequest = @convention(c) (gpointer?, gpointer?) -> gboolean
private let closeRequestSignal: CloseRequest = { _, data in
    let question = Int(bitPattern: data)
    return MainActor.assumeIsolated {
        guard let data = UnsafeMutableRawPointer(bitPattern: question) else { return 0 }
        return Unmanaged<CloseQuestion>.fromOpaque(data).takeUnretainedValue().staysOpen() ? 1 : 0
    }
}

@MainActor
private final class CloseQuestion {
    let staysOpen: @MainActor () -> Bool
    init(_ staysOpen: @escaping @MainActor () -> Bool) { self.staysOpen = staysOpen }
}

/// Asks `staysOpen` when the user closes the window (kept as long as the app runs).
@MainActor
func onCloseRequest(_ window: Widget?, staysOpen: @escaping @MainActor () -> Bool) {
    g_signal_connect_data(
        window, "close-request", unsafeBitCast(closeRequestSignal, to: GCallback.self),
        Unmanaged.passRetained(CloseQuestion(staysOpen)).toOpaque(), nil, GConnectFlags(rawValue: 0))
}

@MainActor
private func run(_ action: Int, argument: Int) {
    guard let data = UnsafeMutableRawPointer(bitPattern: action) else { return }
    Unmanaged<SignalAction>.fromOpaque(data).takeUnretainedValue().action(UnsafeMutableRawPointer(bitPattern: argument))
}

/// Runs `action` once GTK has nothing else to do.
@MainActor
func whenIdle(_ action: @escaping @MainActor () -> Void) {
    g_idle_add_full(
        G_PRIORITY_LOW,
        { data in
            let action = Int(bitPattern: data)
            MainActor.assumeIsolated { run(action, argument: 0) }
            return 0  // once
        }, Unmanaged.passRetained(SignalAction { _ in action() }).toOpaque(),
        { data in data.map { Unmanaged<SignalAction>.fromOpaque($0).release() } })
}

@MainActor
func on<U>(_ instance: UnsafeMutablePointer<U>?, _ signal: String, _ action: @escaping @MainActor () -> Void) {
    let box = Unmanaged.passRetained(SignalAction { _ in action() }).toOpaque()
    g_signal_connect_data(
        instance, signal, unsafeBitCast(simpleSignal, to: GCallback.self), box, releaseAction,
        GConnectFlags(rawValue: 0))
}

/// - Returns: the handler, for `g_signal_handler_disconnect` (which releases the action).
@MainActor @discardableResult
func on<U>(
    _ instance: UnsafeMutablePointer<U>?, _ signal: String,
    with action: @escaping @MainActor (UnsafeMutableRawPointer?) -> Void
) -> gulong {
    let box = Unmanaged.passRetained(SignalAction(action)).toOpaque()
    return g_signal_connect_data(
        instance, signal, unsafeBitCast(argumentSignal, to: GCallback.self), box, releaseAction,
        GConnectFlags(rawValue: 0))
}

@MainActor
func styled(_ widget: Widget?, _ classes: String...) -> Widget? {
    for name in classes { gtk_widget_add_css_class(widget, name) }
    return widget
}

@MainActor
func label(_ text: String, _ classes: String..., xalign: Float = 0, wraps: Bool = false) -> Widget? {
    let widget = gtk_label_new(text)
    for name in classes { gtk_widget_add_css_class(widget, name) }
    gtk_label_set_xalign(cast(widget), xalign)
    if wraps {
        gtk_label_set_wrap(cast(widget), 1)
        if xalign == 0.5 { gtk_label_set_justify(cast(widget), GTK_JUSTIFY_CENTER) }
    }
    return widget
}

@MainActor
func box(_ orientation: GtkOrientation, spacing: Int32, _ children: [Widget?]) -> Widget? {
    let widget = gtk_box_new(orientation, spacing)
    // A missing child (an optional part left out) is skipped: GTK would complain about it.
    for child in children where child != nil { gtk_box_append(cast(widget), child) }
    return widget
}

@MainActor
func margins(_ widget: Widget?, vertical: Int32, horizontal: Int32) -> Widget? {
    gtk_widget_set_margin_top(widget, vertical)
    gtk_widget_set_margin_bottom(widget, vertical)
    gtk_widget_set_margin_start(widget, horizontal)
    gtk_widget_set_margin_end(widget, horizontal)
    return widget
}

@MainActor
func icon(_ name: String, size: Int32 = 16, _ classes: String...) -> Widget? {
    let image = gtk_image_new_from_icon_name(name)
    gtk_image_set_pixel_size(cast(image), size)
    for name in classes { gtk_widget_add_css_class(image, name) }
    return image
}

extension StatusTone {
    /// libadwaita's style class for the tone (`success`, `warning`, `error`; dimmed for the rest).
    var styleClass: String {
        switch self {
        case .success: "success"
        case .warning: "warning"
        case .error: "error"
        case .info: "accent"
        case .neutral: "dim-label"
        }
    }

    /// The mark in a status badge, as the macOS app's symbols (`nil`: no badge).
    var badgeIcon: String? {
        switch self {
        case .success: "object-select-symbolic"
        case .warning: "distanto-exclamation-symbolic"
        case .error: "window-close-symbolic"
        case .info, .neutral: nil
        }
    }
}

/// The tone's mark in a filled circle (the card's state); `nil` for a tone without one.
@MainActor
func statusBadge(_ tone: StatusTone) -> Widget? {
    guard let name = tone.badgeIcon else { return nil }
    let badge = icon(name, size: 10, "status-badge", tone.styleClass)
    gtk_widget_set_valign(badge, GTK_ALIGN_CENTER)
    return badge
}

/// A spinning mark: something is in progress.
@MainActor
func spinner(size: Int32 = 16) -> Widget? {
    let spinner = gtk_spinner_new()
    gtk_widget_set_size_request(spinner, size, size)
    gtk_spinner_start(cast(spinner))
    return spinner
}

/// What screen readers call a widget that shows only an icon (a tooltip is only its description).
@MainActor
func setAccessibleLabel(_ widget: Widget?, _ text: String) {
    var property = GTK_ACCESSIBLE_PROPERTY_LABEL
    var value = GValue()
    g_value_init(&value, GTypes.string)
    g_value_set_string(&value, text)
    gtk_accessible_update_property_value(cast(widget), 1, &property, &value)
    g_value_unset(&value)
}

/// What screen readers say about a widget besides its text (e.g. a step's state, which its mark
/// shows only as a picture).
@MainActor
func setAccessibleDescription(_ widget: Widget?, _ text: String) {
    var property = GTK_ACCESSIBLE_PROPERTY_DESCRIPTION
    var value = GValue()
    g_value_init(&value, GTypes.string)
    g_value_set_string(&value, text)
    gtk_accessible_update_property_value(cast(widget), 1, &property, &value)
    g_value_unset(&value)
}

/// A widget screen readers skip (a picture of what the text next to it says).
@MainActor
func hideFromScreenReaders(_ widget: Widget?) {
    var state = GTK_ACCESSIBLE_STATE_HIDDEN
    var value = GValue()
    g_value_init(&value, GTypes.boolean)
    g_value_set_boolean(&value, 1)
    gtk_accessible_update_state_value(cast(widget), 1, &state, &value)
    g_value_unset(&value)
}

/// GLib's fundamental types for values (`G_TYPE_BOOLEAN`, `G_TYPE_STRING`: C macros Swift does
/// not import).
enum GTypes {
    static let boolean = GType(5 << G_TYPE_FUNDAMENTAL_SHIFT)
    static let string = GType(16 << G_TYPE_FUNDAMENTAL_SHIFT)
}
