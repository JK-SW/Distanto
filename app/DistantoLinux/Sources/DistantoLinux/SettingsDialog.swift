internal import CAdw
import DistantoKit
import Foundation

/// The app's settings, as the macOS app's: the connection options (`AppSettings`), stored in the
/// preferences the connections read them from (`SessionOptions(defaults:question:)`). No updates:
/// on Linux the package manager updates the app.
@MainActor
enum SettingsDialog {
    /// The open one: another is not opened over it (Ctrl+, again, the menu again).
    private static var isOpen = false

    static func present(over window: Widget?) {
        guard !isOpen else { return }
        let group = adw_preferences_group_new()
        adw_preferences_group_set_title(cast(group), AppSettings.connectionSection.translated())
        adw_preferences_group_set_description(cast(group), AppSettings.connectionFooter.translated())
        for option in AppSettings.connectionOptions {
            guard let key = option.defaultsKey else { continue }
            adw_preferences_group_add(cast(group), row(option, key: key))
        }
        let page = adw_preferences_page_new()
        adw_preferences_page_add(cast(page), cast(group))
        let dialog = adw_preferences_dialog_new()
        adw_dialog_set_title(dialog, AppSettings.title.translated())
        adw_preferences_dialog_add(cast(dialog), cast(page))
        isOpen = true
        on(dialog, "closed") { isOpen = false }
        adw_dialog_present(dialog, window)
    }

    /// A switch with the option's title and explanation, on until turned off.
    private static func row(_ option: AppSettings.Option, key: String) -> Widget? {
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
            })
        return row
    }
}
