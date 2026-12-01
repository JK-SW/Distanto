internal import CAdw
import DistantoKit
import Foundation
import Observation

/// The main window, laid out like the macOS app's: the connections on the left, the selected one
/// with the card, the gateway, the certificate and Connect on the right; on the first start the
/// welcome instead. It draws `AppModel` and draws again whenever what it showed changes.
@MainActor
final class MainWindow {
    let model: AppModel
    private(set) var window: Widget?
    private var list: Widget?
    private var cardTile: Widget?
    private var content: OpaquePointer?
    private var split: OpaquePointer?
    /// The connections the list shows (it is rebuilt only when they change).
    private var listed: [ConnectionProfile] = []
    /// What the right side and the card tile show: drawn again only when it changes, so the focus
    /// and the scroll position stay.
    private var drawnContent: Content?
    private var drawnReadiness: CardReadiness?
    /// An alert dialog is open: the next alert waits until it closes.
    private var alertOpen = false
    /// What a running connection (or one being prepared) locks: the selected connection must not change.
    private var lockedWhileBusy: [Widget?] = []
    private var editButtons: [Widget?] = []
    /// The buttons of the shown notices (a module problem, a failure's action, a connection without
    /// a gateway), locked like the others.
    var noticeButtons: [Widget?] = []
    /// Connect, Cancel or Disconnect of the shown connection (it gets the focus back after drawing).
    private var mainButton: Widget?
    private var editorDialog: ProfileEditorDialog?
    private lazy var logWindow = ConnectionLogWindow(model: model)

    private enum Content: Equatable {
        case welcome(Welcome.CardStep, ModuleProblem?)
        case detail(Detail)
    }

    init(model: AppModel) {
        self.model = model
    }

    func present(in application: UnsafeMutablePointer<AdwApplication>?) {
        if let window {  // started again: the same window comes forward
            gtk_window_present(cast(window))
            return
        }
        let window = adw_application_window_new(cast(application))
        self.window = window
        gtk_window_set_title(cast(window), "Distanto")
        gtk_window_set_default_size(cast(window), 920, 620)
        gtk_widget_set_size_request(window, 360, 480)

        let split = adw_navigation_split_view_new()
        self.split = cast(split)
        adw_navigation_split_view_set_min_sidebar_width(cast(split), 260)
        adw_navigation_split_view_set_sidebar(cast(split), sidebar())
        let toolbar = adw_toolbar_view_new()
        content = cast(toolbar)
        let header = titleless(adw_header_bar_new())
        let log = gtk_button_new_from_icon_name("text-x-generic-symbolic")
        gtk_widget_set_tooltip_text(log, LogWindow.title.translated())
        on(log, "clicked") { [weak self] in self?.showLog() }
        adw_header_bar_pack_end(cast(header), log)
        adw_toolbar_view_add_top_bar(cast(toolbar), header)
        adw_navigation_split_view_set_content(cast(split), adw_navigation_page_new(toolbar, "Distanto"))

        // A narrow window: the list and the selected connection become two pages.
        let narrow = adw_breakpoint_new(adw_breakpoint_condition_parse("max-width: 560sp"))
        var collapsed = GValue()
        g_value_init(&collapsed, GTypes.boolean)
        g_value_set_boolean(&collapsed, 1)
        adw_breakpoint_add_setter(narrow, cast(split), "collapsed", &collapsed)
        adw_application_window_add_breakpoint(cast(window), narrow)

        adw_application_window_set_content(cast(window), split)
        // From the app (a failed connection's details) and from the remote desktop's title bar.
        model.openLogWindow = { [weak self] in self?.showLog() }
        model.onShowLog = { [weak self] in self?.showLog() }
        // The picture has a light and a dark style: drawn again when the style changes.
        if let manager = adw_style_manager_get_default() {
            on(
                UnsafeMutablePointer<GObject>(manager), "notify::dark",
                with: { [weak self] _ in
                    // Once, outside the tracking (`update` would start another chain of it).
                    self?.drawnContent = nil
                    self?.draw()
                })
        }
        update()
        followEditor()
        gtk_window_present(cast(window))
        #if DEBUG
            Screenshot.scheduleIfAsked(of: window, model: model)
            // The log window's screenshot (instead of the main window's): it opens at once.
            if ProcessInfo.processInfo.environment["DISTANTO_LOG_SCREENSHOT"] != nil { showLog() }
        #endif
    }

    func showLog() {
        logWindow.present(over: window)
    }

    // MARK: - Drawing what the model says

    /// Draws everything, and again once something it read changes.
    private func update() {
        withObservationTracking {
            draw()
        } onChange: { [weak self] in
            Task { @MainActor in self?.update() }
        }
    }

    private func draw() {
        if listed != model.profiles { fillList() }
        selectListedRow()
        let readiness = model.cardReadiness
        if readiness != drawnReadiness { drawCardTile(readiness) }
        let shown = content(readiness)
        if shown != drawnContent {
            drawnContent = shown
            noticeButtons = []
            // Drawing anew replaces the button: one a user stands on (Cancel during the steps) keeps the focus.
            let hadFocus = mainButton.map { gtk_widget_has_focus($0) != 0 } ?? false
            mainButton = nil
            adw_toolbar_view_set_content(content, shown.flatMap { draw($0) })
            if hadFocus, let mainButton { gtk_widget_grab_focus(mainButton) }
        }
        for button in lockedWhileBusy + editButtons + noticeButtons {
            gtk_widget_set_sensitive(button, model.isBusy ? 0 : 1)
        }
        showAlert()
    }

    /// The editor opens when the model has one (`AppModel.editing`) and closes when it is done.
    /// Only that is followed here: the dialog follows its fields itself, and building it reads them
    /// outside this tracking (else every key typed in it would draw the window again).
    private func followEditor() {
        let editor = withObservationTracking {
            model.editing
        } onChange: { [weak self] in
            Task { @MainActor in self?.followEditor() }
        }
        showEditor(editor)
    }

    private func showEditor(_ editor: ProfileEditor?) {
        if let editor {
            guard editorDialog?.editor !== editor else { return }
            editorDialog?.close()
            let dialog = ProfileEditorDialog(editor: editor, model: model)
            editorDialog = dialog
            dialog.present(over: window)
        } else if let open = editorDialog {
            editorDialog = nil
            open.close()
        }
    }

    private func content(_ readiness: CardReadiness) -> Content? {
        var problem: ModuleProblem?
        if case .moduleProblem(let found) = readiness { problem = found }
        guard !model.profiles.isEmpty else {
            return .welcome(Welcome.CardStep(readiness, locale: Texts.locale), problem)
        }
        guard let profile = model.selectedProfile, let shown = model.connectionDetail else { return nil }
        let session = model.session
        let button = SessionButton(phase: session.phase, running: session.isRunning)
        // Like the macOS app: Connect when ready, Cancel and Disconnect until the client is stopping.
        let enabled = button == .connect ? model.isReadyToConnect : !session.isStopping
        var failureContext: FailureContext?
        if case .failed = shown.session { failureContext = model.failureContext }
        let summary =
            shown.showsOverview
            ? ConnectionSummary(profile: profile, readiness: readiness, gateway: model.shownGatewayStatus) : nil
        return .detail(
            Detail(
                profile: profile, content: shown, summary: summary, button: button, enabled: enabled,
                failureContext: failureContext))
    }

    private func draw(_ content: Content) -> Widget? {
        switch content {
        case .welcome(let card, let problem): welcome(card, problem: problem)
        case .detail(let shown): detail(shown)
        }
    }

    // MARK: - Sidebar

    /// "Connections" with the list, the card at the bottom, then New Connection and Import.
    private func sidebar() -> UnsafeMutablePointer<AdwNavigationPage>? {
        let list = styled(gtk_list_box_new(), "navigation-sidebar")
        self.list = list
        on(list, "row-selected", with: { [weak self] row in self?.rowSelected(row) })
        // Only the user's choice shows the connection in a narrow window, not a selection by the app.
        on(list, "row-activated", with: { [weak self] _ in self?.showConnectionPage() })
        let scroll = gtk_scrolled_window_new()
        gtk_scrolled_window_set_child(cast(scroll), list)
        gtk_widget_set_vexpand(scroll, 1)
        let heading = margins(
            label(ConnectionList.title.translated(), "heading", "dim-label"), vertical: 6, horizontal: 12)

        let tile = styled(gtk_list_box_new(), "boxed-list")
        gtk_list_box_set_selection_mode(cast(tile), GTK_SELECTION_NONE)
        cardTile = tile
        let newConnection = buttonContent(ConnectionCommand.newConnection.title.translated(), icon: "list-add-symbolic")
        gtk_widget_set_hexpand(newConnection, 1)
        gtk_widget_set_halign(newConnection, GTK_ALIGN_START)
        let importFile = styled(gtk_button_new_from_icon_name("document-open-symbolic"), "flat")
        gtk_widget_set_tooltip_text(importFile, ConnectionCommand.importRDPFile.title.translated())
        on(newConnection, "clicked") { [weak self] in self?.model.beginNewProfile() }
        on(importFile, "clicked") { [weak self] in self?.chooseRDPFile() }
        lockedWhileBusy = [newConnection, importFile]
        let actions = box(GTK_ORIENTATION_HORIZONTAL, spacing: 6, [styled(newConnection, "flat"), importFile])
        let bottom = margins(box(GTK_ORIENTATION_VERTICAL, spacing: 6, [tile, actions]), vertical: 8, horizontal: 8)

        let toolbar = adw_toolbar_view_new()
        adw_toolbar_view_add_top_bar(cast(toolbar), titleless(adw_header_bar_new()))
        adw_toolbar_view_set_content(cast(toolbar), box(GTK_ORIENTATION_VERTICAL, spacing: 0, [heading, scroll]))
        adw_toolbar_view_add_bottom_bar(cast(toolbar), bottom)
        return adw_navigation_page_new(toolbar, ConnectionList.title.translated())
    }

    private func fillList() {
        listed = model.profiles
        gtk_list_box_remove_all(cast(list))
        editButtons = []
        for profile in listed {
            let row = adw_action_row_new()
            adw_preferences_row_set_title(cast(row), profile.name)
            adw_preferences_row_set_use_markup(cast(row), 0)
            adw_action_row_set_subtitle(cast(row), profile.computer.description)
            adw_action_row_add_prefix(cast(row), icon("computer-symbolic", "accent"))
            let edit = styled(gtk_button_new_from_icon_name("document-edit-symbolic"), "flat")
            gtk_widget_set_valign(edit, GTK_ALIGN_CENTER)
            gtk_widget_set_tooltip_text(edit, ConnectionCommand.editConnection.title.translated())
            on(edit, "clicked") { [weak self] in self?.model.beginEditing(profile) }
            adw_action_row_add_suffix(cast(row), edit)
            editButtons.append(edit)
            gtk_list_box_append(cast(list), row)
        }
    }

    private func selectListedRow() {
        guard let index = listed.firstIndex(where: { $0.id == model.selectedProfile?.id }),
            let row = gtk_list_box_get_row_at_index(cast(list), Int32(index))
        else { return }
        if gtk_list_box_get_selected_row(cast(list)) != row { gtk_list_box_select_row(cast(list), row) }
    }

    private func rowSelected(_ row: UnsafeMutableRawPointer?) {
        guard let row else { return }
        let index = Int(gtk_list_box_row_get_index(row.assumingMemoryBound(to: GtkListBoxRow.self)))
        guard listed.indices.contains(index) else { return }
        model.select(listed[index].id)
    }

    private func showConnectionPage() {
        adw_navigation_split_view_set_show_content(split, 1)
    }

    /// The card like in the macOS sidebar: its holder or state, with a mark.
    private func drawCardTile(_ readiness: CardReadiness) {
        drawnReadiness = readiness
        gtk_list_box_remove_all(cast(cardTile))
        let row = adw_action_row_new()
        adw_preferences_row_set_use_markup(cast(row), 0)
        adw_preferences_row_set_title(cast(row), CardReadiness.tileTitle.translated())
        adw_action_row_set_subtitle(cast(row), readiness.summary.translated())
        adw_action_row_add_prefix(cast(row), icon("auth-smartcard-symbolic", readiness.tone.styleClass))
        gtk_list_box_append(cast(cardTile), row)
    }

    // MARK: - The selected connection

    func overviewRow(_ row: ConnectionSummary.Row) -> Widget? {
        let name = label(row.kind.label.translated(), "dim-label")
        gtk_widget_set_size_request(name, 110, -1)
        let value = label(
            row.value.text(locale: Texts.locale).translated(), row.value.isState ? "dim-label" : "heading")
        gtk_label_set_ellipsize(cast(value), PANGO_ELLIPSIZE_MIDDLE)
        gtk_widget_set_hexpand(value, 1)
        var parts = [name, value]
        if let mark = row.mark {
            var status = [icon("media-record-symbolic", size: 8, mark.tone.styleClass)]
            if let word = mark.word?.text {
                status.append(label(word.translated(), "caption-heading", mark.tone.styleClass))
            }
            parts.append(box(GTK_ORIENTATION_HORIZONTAL, spacing: 6, status))
        }
        let line = gtk_list_box_row_new()
        gtk_list_box_row_set_activatable(cast(line), 0)
        gtk_list_box_row_set_child(
            cast(line), margins(box(GTK_ORIENTATION_HORIZONTAL, spacing: 12, parts), vertical: 12, horizontal: 14))
        return line
    }

    func connectButton(_ kind: SessionButton, enabled: Bool) -> Widget? {
        let button = styled(gtk_button_new_with_label(kind.title.translated()), "pill")
        if kind == .connect { gtk_widget_add_css_class(button, "suggested-action") }
        gtk_widget_set_size_request(button, 280, 44)
        gtk_widget_set_halign(button, GTK_ALIGN_CENTER)
        gtk_widget_set_sensitive(button, enabled ? 1 : 0)
        mainButton = button
        on(button, "clicked") { [weak self] in
            guard let self else { return }
            if kind == .connect { model.connect() } else { model.session.stop() }
        }
        return button
    }

    // MARK: - Alerts

    /// One alert at a time; closing it clears only that alert, then shows the next one, if any.
    private func showAlert() {
        guard !alertOpen, let alert = model.alert else { return }
        alertOpen = true
        let dialog = adw_alert_dialog_new(alert.title.translated(), alert.message.translated())
        adw_alert_dialog_add_response(cast(dialog), "ok", AppAlert.dismiss.translated())
        on(dialog, "closed") { [weak self] in
            guard let self else { return }
            alertOpen = false
            if model.alert == alert { model.alert = nil }
            showAlert()
        }
        adw_dialog_present(cast(dialog), window)
    }

    // MARK: - Layout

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

    private func titleless(_ header: Widget?) -> Widget? {
        adw_header_bar_set_show_title(cast(header), 0)
        return header
    }

    private func buttonContent(_ title: String, icon: String) -> Widget? {
        let button = gtk_button_new()
        let content = adw_button_content_new()
        adw_button_content_set_icon_name(cast(content), icon)
        adw_button_content_set_label(cast(content), title)
        gtk_button_set_child(cast(button), content)
        return button
    }
}
