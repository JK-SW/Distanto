internal import CAdw
import DistantoKit
import Foundation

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

    #if DEBUG
        /// The dialog a screenshot asks for (`scripts/linux-screenshot.sh`).
        func openDialogsForScreenshot() {
            let environment = ProcessInfo.processInfo.environment
            if environment["DISTANTO_SCREENSHOT_SHORTCUTS"] != nil { showShortcuts() }
            if environment["DISTANTO_SCREENSHOT_SETTINGS"] != nil { SettingsDialog.present(over: window) }
            if environment["DISTANTO_SCREENSHOT_ABOUT"] != nil { AboutDialog.present(over: window) }
        }
    #endif

    /// The main menu's actions (`app.settings`, Ctrl+, as in GNOME's apps; `app.user-guide`, F1, the user
    /// guide on GitHub in the app's language as the macOS app's Help menu; `app.about`), the dialogs over
    /// the main window only (libadwaita shows no dialog without one).
    func addAppActions(to application: UnsafeMutablePointer<AdwApplication>?) {
        addAction("settings", to: application) { [weak self] in
            if let self, let window {
                SettingsDialog.present(over: window) { [weak self] in self?.model.newVersionSettingChanged() }
            }
        }
        addAction("user-guide", to: application) { WebLink.open(ProjectLinks.userGuide(language: Texts.language)) }
        addAction("about", to: application) { [weak self] in
            if let window = self?.window { AboutDialog.present(over: window) }
        }
        for (action, accel) in [("app.settings", "<Control>comma"), ("app.user-guide", "F1")] {
            accel.withCString { accel in
                var accels: [UnsafePointer<CChar>?] = [accel, nil]
                gtk_application_set_accels_for_action(cast(application), action, &accels)
            }
        }
    }

    private func addAction(
        _ name: String, to application: UnsafeMutablePointer<AdwApplication>?, _ run: @escaping @MainActor () -> Void
    ) {
        let action = g_simple_action_new(name, nil)
        on(UnsafeMutablePointer<GObject>(action), "activate", with: { _ in run() })
        g_action_map_add_action(OpaquePointer(application), action)
        g_object_unref(UnsafeMutableRawPointer(action))
    }

    /// The main menu (≡): the settings, the user guide and About, as GNOME's apps have them.
    func mainMenu() -> Widget? {
        let menu = g_menu_new()
        g_menu_append(menu, AppSettings.open.translated(), "app.settings")
        g_menu_append(menu, AppCommand.userGuide.title.translated(), "app.user-guide")
        g_menu_append(menu, AppCommand.about.title.translated(), "app.about")
        let button = gtk_menu_button_new()
        gtk_menu_button_set_icon_name(cast(button), "open-menu-symbolic")
        gtk_menu_button_set_menu_model(
            cast(button), UnsafeMutableRawPointer(menu)?.assumingMemoryBound(to: GMenuModel.self))
        gtk_widget_set_tooltip_text(button, MainMenu.title.translated())
        setAccessibleLabel(button, MainMenu.title.translated())
        g_object_unref(UnsafeMutableRawPointer(menu))
        return button
    }

    /// F10 opens the visible main menu only (one primary menu in the window).
    func makePrimary(_ shown: Widget?) {
        for button in [menuButtons.sidebar, menuButtons.welcome] {
            gtk_menu_button_set_primary(cast(button), button == shown ? 1 : 0)
        }
    }

    /// The log and the keyboard shortcuts on the right, as the macOS app's toolbar; with `menu`
    /// (the welcome, without the sidebar) then the main menu.
    func header(menu: Bool) -> Widget? {
        let header = titleless(adw_header_bar_new())
        let log = gtk_button_new_from_icon_name("text-x-generic-symbolic")
        gtk_widget_set_tooltip_text(log, LogWindow.title.translated())
        setAccessibleLabel(log, LogWindow.title.translated())
        on(log, "clicked") { [weak self] in self?.showLog() }
        let shortcuts = gtk_button_new_from_icon_name("input-keyboard-symbolic")
        gtk_widget_set_tooltip_text(shortcuts, AppCommand.keyboardShortcuts.title.translated())
        setAccessibleLabel(shortcuts, AppCommand.keyboardShortcuts.title.translated())
        on(shortcuts, "clicked") { [weak self] in self?.showShortcuts() }
        if menu {
            menuButtons.welcome = mainMenu()
            adw_header_bar_pack_end(cast(header), menuButtons.welcome)
        }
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
