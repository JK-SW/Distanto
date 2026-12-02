internal import CAdw
import DistantoKit

/// The remote desktop window's keyboard shortcuts (`ClientShortcut`), as the macOS app's window:
/// what to hold, each combination with what it does, and that all others go to Windows.
@MainActor
enum KeyboardShortcutsDialog {
    static func present(over window: Widget?) {
        let rows = ClientShortcut.allCases.map { shortcut in
            let combination = label(shortcut.combination, "key-combination")
            gtk_widget_set_valign(combination, GTK_ALIGN_CENTER)
            let action = label(shortcut.action.translated(), wraps: true)
            gtk_widget_set_hexpand(action, 1)
            return box(GTK_ORIENTATION_HORIZONTAL, spacing: 14, [combination, action])
        }
        // The combinations line up: they share the width of the longest.
        let combinations = gtk_size_group_new(GTK_SIZE_GROUP_HORIZONTAL)
        for row in rows { gtk_size_group_add_widget(combinations, gtk_widget_get_first_child(row)) }
        let content = box(
            GTK_ORIENTATION_VERTICAL, spacing: 16,
            [
                label(ClientShortcut.intro.translated(), "dim-label", wraps: true),
                box(GTK_ORIENTATION_VERTICAL, spacing: 10, rows),
                label(ClientShortcut.others.translated(), "dim-label", wraps: true),
            ])
        g_object_unref(UnsafeMutableRawPointer(combinations))  // the widgets keep it

        let toolbar = adw_toolbar_view_new()
        adw_toolbar_view_add_top_bar(cast(toolbar), adw_header_bar_new())
        adw_toolbar_view_set_content(cast(toolbar), margins(content, vertical: 12, horizontal: 24))
        let dialog = adw_dialog_new()
        adw_dialog_set_title(dialog, ClientShortcut.title.translated())
        adw_dialog_set_content_width(dialog, 460)
        adw_dialog_set_child(dialog, toolbar)
        adw_dialog_present(dialog, window)
    }
}
