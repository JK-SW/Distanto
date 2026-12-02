internal import CAdw
import DistantoKit

// The main window's header and layout helpers.

extension MainWindow {
    /// The picture has a light and a dark style and the accent colour: painted again when the
    /// style or the theme (Ubuntu's accent colours are its Yaru themes) changes.
    func redrawPicturesOnStyleChanges() {
        if let manager = adw_style_manager_get_default() {
            on(
                UnsafeMutablePointer<GObject>(manager), "notify::dark",
                with: { [weak self] _ in redrawIllustrations(under: self?.window) })
        }
        if let settings = gtk_settings_get_default() {
            on(
                UnsafeMutableRawPointer(settings).assumingMemoryBound(to: GObject.self), "notify::gtk-theme-name",
                with: { [weak self] _ in redrawIllustrations(under: self?.window) })
        }
    }

    func showShortcuts() {
        KeyboardShortcutsDialog.present(over: window)
    }

    /// The log and the keyboard shortcuts on the right, as the macOS app's toolbar.
    func header() -> Widget? {
        let header = titleless(adw_header_bar_new())
        let log = gtk_button_new_from_icon_name("text-x-generic-symbolic")
        gtk_widget_set_tooltip_text(log, LogWindow.title.translated())
        on(log, "clicked") { [weak self] in self?.showLog() }
        let shortcuts = gtk_button_new_from_icon_name("input-keyboard-symbolic")
        gtk_widget_set_tooltip_text(shortcuts, AppCommand.keyboardShortcuts.title.translated())
        on(shortcuts, "clicked") { [weak self] in self?.showShortcuts() }
        adw_header_bar_pack_end(cast(header), shortcuts)
        adw_header_bar_pack_end(cast(header), log)
        return header
    }

    func centered(_ children: [Widget?]) -> Widget? {
        let column = box(GTK_ORIENTATION_VERTICAL, spacing: 28, children)
        gtk_widget_set_valign(column, GTK_ALIGN_CENTER)
        let clamp = adw_clamp_new()
        adw_clamp_set_maximum_size(cast(clamp), 480)
        adw_clamp_set_child(cast(clamp), margins(column, vertical: 24, horizontal: 24))
        let scroll = gtk_scrolled_window_new()
        gtk_scrolled_window_set_policy(cast(scroll), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_child(cast(scroll), clamp)
        return scroll
    }

    func titleless(_ header: Widget?) -> Widget? {
        adw_header_bar_set_show_title(cast(header), 0)
        return header
    }

    func buttonContent(_ title: String, icon: String) -> Widget? {
        let button = gtk_button_new()
        let content = adw_button_content_new()
        adw_button_content_set_icon_name(cast(content), icon)
        adw_button_content_set_label(cast(content), title)
        gtk_button_set_child(cast(button), content)
        return button
    }
}
