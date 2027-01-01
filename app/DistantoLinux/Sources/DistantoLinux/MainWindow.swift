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
    private(set) var list: Widget?
    private var cardTile: Widget?
    /// The welcome (without the sidebar, as the macOS app's) or the connections.
    private var pages: OpaquePointer?
    private var welcomePage: OpaquePointer?
    private var content: OpaquePointer?
    private var split: OpaquePointer?
    /// The connections the list shows (it is rebuilt only when they change).
    private(set) var listed: [ConnectionProfile] = []
    /// What the right side and the card tile show: drawn again only when it changes, so the focus
    /// and the scroll position stay.
    private var drawnContent: Content?
    private var drawnTile: CardTile?
    /// An alert dialog is open: the next alert waits until it closes.
    var alertOpen = false
    /// The question before deleting from a connection's menu, while it is open.
    var deleteQuestion: UnsafeMutablePointer<AdwDialog>?
    /// The listed connections' rows: what changes in them while connections run.
    private var rows: [ConnectionRow] = []
    /// Closing the window quits; with connections open it asks, then waits for the clients to end.
    var quit = PendingQuit()
    var quitQuestionOpen = false
    /// The buttons of the shown notices (a module problem, a failure's action, a connection without
    /// a gateway), locked while the selected connection runs.
    var noticeButtons: [Widget?] = []
    /// Those that connect again after a failure.
    var failureButtons: [Widget?] = []
    /// The main menu on the sidebar and on the welcome (the visible one opens with F10).
    var menuButtons: (sidebar: Widget?, welcome: Widget?)
    /// Connect, Cancel or Disconnect of the shown connection (it gets the focus back after drawing).
    private var mainButton: Widget?
    /// The spinner next to the card's state in the overview, shown in place (`showCardActivity`).
    var cardSpinner: Widget?
    var editorDialog: ProfileEditorDialog?
    private lazy var logWindow = ConnectionLogWindow(model: model)

    private struct ConnectionRow {
        let profile: ConnectionProfile
        let row: Widget?
        /// Holds the icon of the status, in the place of the edit button.
        let mark: Widget?
        let edit: Widget?
        /// What it shows (drawn again only when it changes).
        var status: ConnectionRowStatus?
    }

    private enum Content: Equatable {
        case welcome(Welcome.CardStep, StatusTone, ModuleProblem?)
        case detail(Detail)
    }

    /// What the card tile shows.
    private struct CardTile: Equatable {
        let readiness: CardReadiness
        let active: Bool
        /// The card software checks the card (else it is read).
        let checking: Bool
    }

    init(model: AppModel) {
        self.model = model
    }

    func present(in application: UnsafeMutablePointer<AdwApplication>?) {
        if let window {  // started again: the same window comes forward
            gtk_window_present(cast(window))
            return
        }
        AppStyle.install()
        addAppActions(to: application)
        let window = adw_application_window_new(cast(application))
        self.window = window
        gtk_window_set_title(cast(window), "Distanto")
        gtk_window_set_default_size(cast(window), 920, 620)
        gtk_widget_set_size_request(window, 360, 480)

        let split = adw_navigation_split_view_new()
        self.split = cast(split)
        // A fixed width, as the macOS app's sidebar starts (libadwaita's sidebar cannot be dragged).
        adw_navigation_split_view_set_min_sidebar_width(cast(split), 300)
        adw_navigation_split_view_set_max_sidebar_width(cast(split), 300)
        adw_navigation_split_view_set_sidebar(cast(split), sidebar())
        let toolbar = adw_toolbar_view_new()
        content = cast(toolbar)
        adw_toolbar_view_add_top_bar(cast(toolbar), header(menu: false))
        adw_navigation_split_view_set_content(cast(split), adw_navigation_page_new(toolbar, "Distanto"))
        let welcome = adw_toolbar_view_new()
        welcomePage = cast(welcome)
        adw_toolbar_view_add_top_bar(cast(welcome), header(menu: true))
        let pages = gtk_stack_new()
        self.pages = cast(pages)
        gtk_stack_add_named(cast(pages), welcome, Page.welcome)
        gtk_stack_add_named(cast(pages), split, Page.connections)

        // A narrow window: the list and the selected connection become two pages.
        let narrow = adw_breakpoint_new(adw_breakpoint_condition_parse("max-width: 560sp"))
        var collapsed = GValue()
        g_value_init(&collapsed, GTypes.boolean)
        g_value_set_boolean(&collapsed, 1)
        adw_breakpoint_add_setter(narrow, cast(split), "collapsed", &collapsed)
        adw_application_window_add_breakpoint(cast(window), narrow)

        adw_application_window_set_content(cast(window), pages)
        // From the app (a failed connection's details) and from the remote desktop's title bar.
        model.openLogWindow = { [weak self] in self?.showLog() }
        model.onShowLog = { [weak self] in self?.logWindow.present(over: nil) }
        followDesktops(from: window)
        redrawPicturesOnStyleChanges()
        update()
        followEditor()
        gtk_window_present(cast(window))
        #if DEBUG
            Screenshot.scheduleIfAsked(of: window, model: model)
            // The log window's screenshot (instead of the main window's): it opens at once.
            if ProcessInfo.processInfo.environment["DISTANTO_LOG_SCREENSHOT"] != nil { showLog() }
            openDialogsForScreenshot()
        #endif
    }

    func showLog() {
        logWindow.present(over: window)
    }

    /// The pages of the window (`pages`).
    private enum Page {
        static let welcome = "welcome"
        static let connections = "connections"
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
        showRowStatuses()
        let readiness = model.cardReadiness
        let tile = CardTile(readiness: readiness, active: model.isCardActive, checking: model.cards.isChecking)
        if tile != drawnTile { drawCardTile(tile) }
        let shown = content(readiness)
        if shown != drawnContent {
            drawnContent = shown
            noticeButtons = []
            failureButtons = []
            // Drawing anew replaces the button: one a user stands on (Cancel during the steps) keeps the focus.
            let hadFocus = mainButton.map { gtk_widget_has_focus($0) != 0 } ?? false
            mainButton = nil
            cardSpinner = nil
            let drawn = shown.flatMap { draw($0) }
            if case .welcome = shown {
                adw_toolbar_view_set_content(welcomePage, drawn)
                adw_toolbar_view_set_content(content, nil)
                gtk_stack_set_visible_child_name(pages, Page.welcome)
                makePrimary(menuButtons.welcome)
            } else {
                adw_toolbar_view_set_content(content, drawn)
                adw_toolbar_view_set_content(welcomePage, nil)
                gtk_stack_set_visible_child_name(pages, Page.connections)
                makePrimary(menuButtons.sidebar)
            }
            if hadFocus, let mainButton { gtk_widget_grab_focus(mainButton) }
        }
        showDeleteQuestion()
        showCardActivity()
        enableNoticeButtons()
        showAlert()
    }

    private func content(_ readiness: CardReadiness) -> Content? {
        var problem: ModuleProblem?
        if case .moduleProblem(let found) = readiness { problem = found }
        guard !model.profiles.isEmpty else {
            return .welcome(Welcome.CardStep(readiness, locale: Texts.locale), readiness.stepTone, problem)
        }
        guard let profile = model.selectedProfile, let shown = model.connectionDetail else { return nil }
        let button = model.sessionButton
        // Like the macOS app: Connect when ready, Cancel and Disconnect until the client is stopping.
        let enabled = button == .connect ? model.isReadyToConnect : !model.session.isStopping
        var failureContext: FailureContext?
        if case .failed = shown.session { failureContext = model.failureContext }
        let summary =
            shown.showsOverview
            ? ConnectionSummary(profile: profile, readiness: readiness, gateway: model.shownGatewayStatus) : nil
        return .detail(
            Detail(
                profile: profile, content: shown, summary: summary, button: button, enabled: enabled,
                showsDesktopButton: model.selectedDesktop != nil, failureContext: failureContext))
    }

    private func draw(_ content: Content) -> Widget? {
        switch content {
        case .welcome(let card, let tone, let problem): welcome(card, tone: tone, problem: problem)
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
        openMenus(in: list)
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
        let actions = box(GTK_ORIENTATION_HORIZONTAL, spacing: 6, [styled(newConnection, "flat"), importFile])
        let bottom = margins(box(GTK_ORIENTATION_VERTICAL, spacing: 6, [tile, actions]), vertical: 8, horizontal: 8)

        let toolbar = adw_toolbar_view_new()
        // The main menu on the sidebar, as GNOME's apps with a sidebar (also in a narrow window).
        let header = titleless(adw_header_bar_new())
        menuButtons.sidebar = mainMenu()
        adw_header_bar_pack_end(cast(header), menuButtons.sidebar)
        adw_toolbar_view_add_top_bar(cast(toolbar), header)
        adw_toolbar_view_set_content(cast(toolbar), box(GTK_ORIENTATION_VERTICAL, spacing: 0, [heading, scroll]))
        adw_toolbar_view_add_bottom_bar(cast(toolbar), bottom)
        return adw_navigation_page_new(toolbar, ConnectionList.title.translated())
    }

    private func fillList() {
        listed = model.profiles
        gtk_list_box_remove_all(cast(list))
        rows = []
        for profile in listed {
            let row = adw_action_row_new()
            adw_preferences_row_set_title(cast(row), profile.name)
            adw_preferences_row_set_use_markup(cast(row), 0)
            adw_action_row_set_subtitle(cast(row), profile.computer.description)
            adw_action_row_add_prefix(cast(row), icon("distanto-computer-symbolic", size: 20, "accent"))
            let edit = styled(gtk_button_new_from_icon_name("distanto-sliders-symbolic"), "flat")
            gtk_widget_set_valign(edit, GTK_ALIGN_CENTER)
            gtk_widget_set_tooltip_text(edit, ConnectionCommand.editConnection.title.translated())
            on(edit, "clicked") { [weak self] in self?.model.beginEditing(profile) }
            let mark = box(GTK_ORIENTATION_HORIZONTAL, spacing: 0, [])
            gtk_widget_set_visible(mark, 0)
            adw_action_row_add_suffix(cast(row), mark)
            // The row's own relation to its subtitle would win over the description with the status.
            gtk_accessible_reset_relation(cast(row), GTK_ACCESSIBLE_RELATION_DESCRIBED_BY)
            setAccessibleDescription(row, profile.computer.description)
            adw_action_row_add_suffix(cast(row), edit)
            // Shows the connection's remote desktop, or connects.
            onDoubleClick(row) { [weak self] in self?.model.open(profile.id) }
            rows.append(ConnectionRow(profile: profile, row: row, mark: mark, edit: edit))
            gtk_list_box_append(cast(list), row)
        }
    }

    /// How each connection is doing, as an icon: the row keeps its height. It takes the place of the
    /// edit button, which a running connection does not offer. The words are in the tooltip and for
    /// screen readers.
    private func showRowStatuses() {
        for index in rows.indices {
            let shown = rows[index]
            gtk_widget_set_visible(shown.edit, model.isActive(shown.profile) ? 0 : 1)
            let status = model.rowStatus(of: shown.profile.id)
            guard status != shown.status else { continue }
            rows[index].status = status
            let title = status?.title.translated()
            setAccessibleDescription(
                shown.row, [shown.profile.computer.description, title].compactMap(\.self).joined(separator: ", "))
            gtk_widget_set_tooltip_text(shown.mark, title)
            if let old = gtk_widget_get_first_child(shown.mark) { gtk_box_remove(cast(shown.mark), old) }
            if let status { gtk_box_append(cast(shown.mark), statusIcon(status)) }
            gtk_widget_set_visible(shown.mark, status == nil ? 0 : 1)
        }
    }

    /// As wide as the edit button it replaces.
    private func statusIcon(_ status: ConnectionRowStatus) -> Widget? {
        let picture = status.mark.iconName.map { icon($0, status.tone.styleClass) } ?? spinner()
        gtk_widget_set_size_request(picture, 34, 16)
        gtk_widget_set_valign(picture, GTK_ALIGN_CENTER)
        // The row's description says it.
        hideFromScreenReaders(picture)
        return picture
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

    func showConnectionPage() {
        adw_navigation_split_view_set_show_content(split, 1)
    }

    /// The card like in the macOS sidebar: its holder (or "Smart Card") and state, with a badge or a
    /// spinner while the card is read or checked.
    private func drawCardTile(_ tile: CardTile) {
        drawnTile = tile
        let readiness = tile.readiness
        gtk_list_box_remove_all(cast(cardTile))
        let row = adw_action_row_new()
        adw_preferences_row_set_use_markup(cast(row), 0)
        if let certificate = readiness.certificate {
            adw_preferences_row_set_title(cast(row), certificate.holderName)
        } else {
            adw_preferences_row_set_title(cast(row), CardReadiness.tileTitle.translated())
        }
        adw_action_row_set_subtitle(cast(row), readiness.summary.translated())
        adw_action_row_add_prefix(cast(row), icon("distanto-card-symbolic", size: 20, readiness.tone.styleClass))
        if tile.active {
            // As the macOS app's: what the spinner is waiting for.
            let spinning = spinner()
            gtk_widget_set_tooltip_text(
                spinning,
                (tile.checking ? CardReadiness.checking : CardReadiness.reading.summary).translated())
            adw_action_row_add_suffix(cast(row), spinning)
        } else if let badge = statusBadge(readiness.tone) {
            adw_action_row_add_suffix(cast(row), badge)
        }
        gtk_list_box_append(cast(cardTile), row)
    }

    // MARK: - The selected connection

    func connectButton(_ kind: SessionButton, enabled: Bool) -> Widget? {
        let button = styled(gtk_button_new_with_label(kind.title.translated()), "pill")
        // Show Desktop is the suggested one when there is a desktop.
        if kind == .connect, model.selectedDesktop == nil { gtk_widget_add_css_class(button, "suggested-action") }
        gtk_widget_set_size_request(button, 280, 44)
        gtk_widget_set_halign(button, GTK_ALIGN_CENTER)
        gtk_widget_set_sensitive(button, enabled ? 1 : 0)
        mainButton = button
        on(button, "clicked") { [weak self] in
            if kind == .connect { self?.model.connect() } else { self?.model.stopSelected() }
        }
        return button
    }
}

extension ConnectionRowStatus.Mark {
    /// As the macOS app's symbols; `nil`: a spinner.
    fileprivate var iconName: String? {
        switch self {
        case .progress: nil
        case .clock: "distanto-clock-symbolic"
        case .key: "distanto-key-symbolic"
        case .checkmark: "distanto-check-symbolic"
        case .arrows: "distanto-reconnect-symbolic"
        case .warning: "dialog-warning-symbolic"
        }
    }
}
