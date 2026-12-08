internal import CAdw
import DistantoKit
import Foundation

/// The app's settings, as the macOS app's: the connection options (`AppSettings`), stored in the
/// preferences the connections read them from (`SessionOptions(defaults:question:)`), and the daily
/// check for a newer version (`NewVersionCheck`; the package manager installs it).
@MainActor
enum SettingsDialog {
    /// The open one: another is not opened over it (Ctrl+, again, the menu again).
    private static var isOpen = false

    /// - Parameter changed: a setting was switched (the main window follows the version check's).
    static func present(over window: Widget?, changed: @escaping @MainActor () -> Void = {}) {
        guard !isOpen else { return }
        let group = adw_preferences_group_new()
        adw_preferences_group_set_title(cast(group), AppSettings.connectionSection.translated())
        adw_preferences_group_set_description(cast(group), AppSettings.connectionFooter.translated())
        for option in AppSettings.connectionOptions {
            guard let key = option.defaultsKey else { continue }
            adw_preferences_group_add(cast(group), row(option, key: key, changed: changed))
        }
        let updates = adw_preferences_group_new()
        if let key = AppSettings.Option.automaticUpdates.defaultsKey {
            adw_preferences_group_add(cast(updates), row(.automaticUpdates, key: key, changed: changed))
        }
        let page = adw_preferences_page_new()
        adw_preferences_page_add(cast(page), cast(group))
        adw_preferences_page_add(cast(page), cast(updates))
        let dialog = adw_preferences_dialog_new()
        adw_dialog_set_title(dialog, AppSettings.title.translated())
        adw_preferences_dialog_add(cast(dialog), cast(page))
        fitHeight(dialog, page: page)
        isOpen = true
        on(dialog, "closed") { isOpen = false }
        adw_dialog_present(dialog, window)
    }

    /// The dialog as tall as the page's content, which libadwaita leaves a little short (the page
    /// scrolled): once laid out (the scroll bar learns the heights), it grows by what is hidden.
    /// It still scrolls when the window is too low for it.
    private static func fitHeight(_ dialog: UnsafeMutablePointer<AdwDialog>?, page: Widget?) {
        guard let scrolled = gtk_widget_get_first_child(page),
            g_type_check_instance_is_a(cast(scrolled), gtk_scrolled_window_get_type()) != 0,
            let adjustment = gtk_scrolled_window_get_vadjustment(cast(scrolled))
        else { return }
        var asked: Int32 = 0
        let fit: @MainActor (UnsafeMutableRawPointer?) -> Void = { _ in
            let visible = gtk_adjustment_get_page_size(adjustment)
            let hidden = Int32((gtk_adjustment_get_upper(adjustment) - visible).rounded(.up))
            // The dialog's content: its header bar and the page (the dialog widget itself may
            // cover the whole window).
            guard visible > 0, hidden > 0, let content = adw_dialog_get_child(dialog) else { return }
            let height = gtk_widget_get_height(content) + hidden
            guard height > asked else { return }  // once more for each new height, no loop
            asked = height
            adw_dialog_set_content_height(dialog, height)
        }
        on(adjustment, "notify::upper", with: fit)
        on(adjustment, "notify::page-size", with: fit)
    }

    /// A switch with the option's title and explanation, on until turned off.
    private static func row(
        _ option: AppSettings.Option, key: String, changed: @escaping @MainActor () -> Void
    ) -> Widget? {
        let row = adw_switch_row_new()
        adw_preferences_row_set_use_markup(cast(row), 0)
        adw_preferences_row_set_title(cast(row), option.title.translated())
        adw_action_row_set_subtitle(cast(row), option.explanation().translated())
        let isOn = LinuxPaths.preferences.object(forKey: key) as? Bool ?? SessionOptions.onByDefault
        adw_switch_row_set_active(cast(row), isOn ? 1 : 0)
        on(
            row, "notify::active",
            with: { _ in
                LinuxPaths.preferences.set(adw_switch_row_get_active(cast(row)) != 0, forKey: key)
                LinuxPaths.savePreferences()
                changed()
            })
        return row
    }
}
