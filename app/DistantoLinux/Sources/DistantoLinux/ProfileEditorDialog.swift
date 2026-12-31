internal import CAdw
import DistantoKit
import Foundation
import Observation

/// The connection editor: the macOS sheet's sections and fields in the same order (DistantoKit
/// `ProfileEditor` decides them, their texts, choices and checks), as a libadwaita preferences page
/// with Cancel and Save in its header. Typing changes the editor; what depends on it (the messages
/// under the fields, Save) follows without the fields being rebuilt.
@MainActor
final class ProfileEditorDialog {
    let editor: ProfileEditor
    private let model: AppModel
    /// Kept (own reference) until it closed; afterwards nothing in it is touched.
    private var dialog: UnsafeMutablePointer<AdwDialog>?
    private var closed = false
    private var save: Widget?
    private var computerRow: Widget?
    private var gatewayRow: Widget?
    private var moduleRow: Widget?
    private var computerMessage: Widget?
    private var gatewayMessage: Widget?
    private var moduleMessage: Widget?
    private var windowSizeRow: Widget?
    private var fullScreenDisplays: Choice<DisplayChoice?>?
    /// The connected displays, followed while the editor is open (`followDisplays`).
    private var displays: [ConnectedDisplay] = []
    private var displaysHandler: gulong = 0
    private var duplicate: Widget?
    private var sameConnection: Widget?
    private var signInNote: Widget?
    private var securityRow: Widget?
    private var certificates: Choice<String?>?
    /// The combo rows' choices: their signals hold them only weakly.
    private var choices: [AnyObject] = []

    init(editor: ProfileEditor, model: AppModel) {
        self.editor = editor
        self.model = model
    }

    func present(over window: Widget?) {
        let page = adw_preferences_page_new()
        if editor.isImported { add(importedGroup(), to: page) }
        add(connectionGroup(), to: page)
        add(displayGroup(), to: page)
        add(sharingGroup(), to: page)
        add(advancedGroup(), to: page)
        if !editor.isNew { add(savedConnectionGroup(), to: page) }

        let header = adw_header_bar_new()
        adw_header_bar_set_show_start_title_buttons(cast(header), 0)
        adw_header_bar_set_show_end_title_buttons(cast(header), 0)
        let cancel = gtk_button_new_with_label(ProfileEditor.Action.cancel.title.translated())
        on(cancel, "clicked") { [weak self] in self?.close() }
        let save = styled(gtk_button_new_with_label(ProfileEditor.Action.save.title.translated()), "suggested-action")
        self.save = save
        on(save, "clicked") { [weak self] in self?.saveProfile() }
        adw_header_bar_pack_start(cast(header), cancel)
        adw_header_bar_pack_end(cast(header), save)

        let toolbar = adw_toolbar_view_new()
        adw_toolbar_view_add_top_bar(cast(toolbar), header)
        let banner = adw_banner_new("")
        sameConnection = banner
        adw_banner_set_use_markup(cast(banner), 0)
        adw_toolbar_view_add_top_bar(cast(toolbar), banner)
        adw_toolbar_view_set_content(cast(toolbar), page)
        let dialog = adw_dialog_new()
        g_object_ref_sink(UnsafeMutableRawPointer(dialog))
        self.dialog = dialog
        adw_dialog_set_content_width(dialog, 560)
        adw_dialog_set_content_height(dialog, 620)
        adw_dialog_set_child(dialog, toolbar)
        // Escape, the window closing, Cancel or Save: the editor is done with.
        // Emitted after the closing animation: this object may be gone by then (the window let go of
        // it on Save), the dialog is released either way.
        let displaysHandler = displaysHandler  // stopped also when this object is gone
        on(dialog, "closed") { [weak self] in
            ConnectedDisplay.stopFollowingDisplays(displaysHandler)
            if let self {
                closed = true
                if model.editing === editor { model.editing = nil }
                self.dialog = nil
            }
            g_object_unref(UnsafeMutableRawPointer(dialog))  // still alive while it emits the signal
        }
        follow()
        adw_dialog_present(dialog, window)
    }

    func close() {
        guard !closed else { return }
        adw_dialog_close(dialog)
    }

    private func saveProfile() {
        guard let profile = editor.makeProfile() else { return }
        model.save(profile)  // closes the editor (`AppModel.editing`)
    }

    /// Updates what depends on the fields, and again when they change.
    private func follow() {
        guard !closed else { return }
        withObservationTracking {
            certificates?.replaceOptions(with: certificateOptions(), selected: editor.certificateSHA1)
            gtk_widget_set_tooltip_text(
                securityRow, editor.securityHelp.map { $0.translated() }.joined(separator: " "))
            gtk_widget_set_sensitive(save, editor.canSave ? 1 : 0)
            let same = editor.sameConnectionMessage
            if let same { adw_banner_set_title(cast(sameConnection), same.translated()) }
            adw_banner_set_revealed(cast(sameConnection), same == nil ? 0 : 1)
            if let duplicate {
                gtk_widget_set_sensitive(duplicate, editor.canDuplicate ? 1 : 0)
                gtk_widget_set_tooltip_text(duplicate, editor.duplicateHelp?.translated())
            }
            show(editor.computerMessage, in: computerMessage, for: computerRow)
            show(editor.gatewayMessage, in: gatewayMessage, for: gatewayRow)
            show(editor.moduleMessage, in: moduleMessage, for: moduleRow)
            gtk_widget_set_visible(windowSizeRow, editor.showsWindowSize ? 1 : 0)
            showDisplays()
            if let note = editor.windowsSignInNote { gtk_label_set_text(cast(signInNote), note.translated()) }
            gtk_widget_set_visible(signInNote, editor.windowsSignInNote == nil ? 0 : 1)
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    /// Advice for an empty field dimmed, an error that blocks saving in red, with its field (the
    /// messages are below the group's rows).
    private func show(_ message: ProfileEditor.Message?, in label: Widget?, for row: Widget?) {
        if message?.isError == true {
            gtk_widget_add_css_class(row, "error")
        } else {
            gtk_widget_remove_css_class(row, "error")
        }
        gtk_widget_set_visible(label, message == nil ? 0 : 1)
        guard let message else { return }
        gtk_label_set_text(cast(label), message.text.translated())
        gtk_widget_remove_css_class(label, message.isError ? "dim-label" : "error")
        gtk_widget_add_css_class(label, message.isError ? "error" : "dim-label")
    }

    // MARK: - Sections

    private func importedGroup() -> Widget? {
        let group = self.group(ProfileEditor.Section.importedConnection)
        let text = label(ProfileEditor.importWarning.translated(), "warning", wraps: true)
        // The whole width of the group (a wrapping label asks only for a few words' width).
        gtk_widget_set_hexpand(text, 1)
        let warning = box(
            GTK_ORIENTATION_HORIZONTAL, spacing: 12, [icon("security-medium-symbolic", size: 24, "warning"), text])
        adw_preferences_group_add(cast(group), margins(warning, vertical: 6, horizontal: 6))
        return group
    }

    private func connectionGroup() -> Widget? {
        let group = self.group(ProfileEditor.Section.connection)
        adw_preferences_group_add(cast(group), entryRow(.name, editor.name) { [weak self] in self?.editor.name = $0 })
        computerRow = entryRow(.computer, editor.computer) { [weak self] in self?.editor.computer = $0 }
        adw_preferences_group_add(cast(group), computerRow)
        computerMessage = messageLabel(in: group)
        gatewayRow = entryRow(.gateway, editor.gateway) { [weak self] in self?.editor.gateway = $0 }
        adw_preferences_group_add(cast(group), gatewayRow)
        gatewayMessage = messageLabel(in: group)
        return group
    }

    private func displayGroup() -> Widget? {
        let group = self.group(ProfileEditor.Section.display)
        let modes = DisplaySettings.Mode.allCases.map { ($0, $0.title.translated()) }
        adw_preferences_group_add(
            cast(group),
            comboRow(.showAs, modes, selected: editor.displayMode) { [weak self] in self?.editor.displayMode = $0 })
        // The display's size is not known here yet: every preset is offered.
        let sizes: [(WindowSize?, String)] =
            [(nil, ProfileEditor.automaticWindowSize(locale: Texts.locale).translated())]
            + editor.windowSizes { _ in true }.map { (Optional($0), $0.description) }
        let windowSize = comboRow(.windowSize, sizes, selected: editor.windowSize) { [weak self] in
            self?.editor.windowSize = $0
        }
        windowSizeRow = windowSize
        adw_preferences_group_add(cast(group), windowSize)
        displays = ConnectedDisplay.linuxCurrent
        let fullScreenDisplays = Choice(
            field: .fullScreenDisplay, displayOptions(), selected: editor.fullScreenDisplay
        ) { [weak self] in self?.editor.fullScreenDisplay = $0 }
        self.fullScreenDisplays = fullScreenDisplays
        choices.append(fullScreenDisplays)
        adw_preferences_group_add(cast(group), fullScreenDisplays.row)
        displaysHandler = ConnectedDisplay.followDisplays { [weak self] in
            guard let self, !closed else { return }
            displays = ConnectedDisplay.linuxCurrent
            showDisplays()
        }
        let scales: [(Int?, String)] =
            [(nil, ProfileEditor.automatic.translated())]
            + editor.scales.map { (Optional($0), ProfileEditor.percent($0, locale: Texts.locale)) }
        adw_preferences_group_add(
            cast(group), comboRow(.scale, scales, selected: editor.scale) { [weak self] in self?.editor.scale = $0 })
        return group
    }

    private func sharingGroup() -> Widget? {
        let group = self.group(ProfileEditor.Section.sharingAndInput)
        adw_preferences_group_add(
            cast(group), switchRow(.clipboard, editor.clipboard) { [weak self] in self?.editor.clipboard = $0 })
        adw_preferences_group_add(
            cast(group), switchRow(.audio, editor.audio) { [weak self] in self?.editor.audio = $0 })
        adw_preferences_group_add(
            cast(group),
            switchRow(.scrollDirection, editor.scrollLikeThisMac) { [weak self] in
                self?.editor.scrollLikeThisMac = $0
            })
        return group
    }

    /// Closed unless the connection uses one of its settings; only the user closes it again.
    private func advancedGroup() -> Widget? {
        let group = adw_preferences_group_new()
        let expander = adw_expander_row_new()
        adw_preferences_row_set_title(cast(expander), ProfileEditor.Section.advanced.title.translated())
        adw_expander_row_set_expanded(cast(expander), editor.usesAdvancedSettings ? 1 : 0)

        adw_expander_row_add_row(cast(expander), certificateRow())

        let remembered = model.rememberedSecurity(for: editor.id)
        let security = comboRow(
            .security, ConnectionSecurity.allCases.map { ($0, $0.title(remembered: remembered).translated()) },
            selected: editor.security
        ) { [weak self] in self?.editor.security = $0 }
        securityRow = security  // its explanation follows the choices (`follow`)
        adw_expander_row_add_row(cast(expander), security)

        let signIn = WindowsSignIn.allCases.map { ($0, $0.title.translated()) }
        adw_expander_row_add_row(
            cast(expander),
            comboRow(.windowsSignIn, signIn, selected: editor.windowsSignIn) { [weak self] in
                self?.editor.windowsSignIn = $0
            })
        let note = noteLabel("")
        signInNote = note
        adw_expander_row_add_row(cast(expander), note)

        if editor.keepSessionActiveAvailable {
            adw_expander_row_add_row(
                cast(expander),
                switchRow(.keepSessionActive, editor.keepSessionActive) { [weak self] in
                    self?.editor.keepSessionActive = $0
                })
            adw_expander_row_add_row(cast(expander), noteLabel(ProfileEditor.keepSessionActiveNote.translated()))
        }

        moduleRow = entryRow(.module, editor.pkcs11Module) { [weak self] in self?.editor.pkcs11Module = $0 }
        adw_expander_row_add_row(cast(expander), moduleRow)
        adw_preferences_group_add(cast(group), expander)
        // Also while the section is closed: a module that blocks saving says so.
        moduleMessage = messageLabel(in: group)
        if let footer = ProfileEditor.Section.advanced.footer {
            adw_preferences_group_add(
                cast(group), margins(label(footer.translated(), "dim-label", wraps: true), vertical: 6, horizontal: 6))
        }
        return group
    }

    /// The valid sign-in certificates of the inserted card, and the chosen one if it is not on it;
    /// follows the card (`follow`).
    private func certificateRow() -> Widget? {
        let choice = Choice(
            field: .certificate, certificateOptions(), selected: editor.certificateSHA1
        ) { [weak self] in self?.editor.certificateSHA1 = $0 }
        certificates = choice
        choices.append(choice)
        return choice.row
    }

    private func certificateOptions() -> [(String?, String)] {
        let offered = ProfileEditor.certificates(on: model.cards.certificates, at: Date())
        var certificates: [(String?, String)] = [(nil, ProfileEditor.automaticCertificate.translated())]
        certificates += offered.map {
            (Optional($0.sha1), ProfileEditor.certificate($0, locale: Texts.locale).translated())
        }
        if editor.chosenCertificateIsMissing(from: offered) {
            certificates.append((editor.certificateSHA1, ProfileEditor.certificateNotOnCard.translated()))
        }
        return certificates
    }

    // MARK: - Rows

    private func group(_ section: ProfileEditor.Section) -> Widget? {
        let group = adw_preferences_group_new()
        adw_preferences_group_set_title(cast(group), section.title.translated())
        if let footer = section.footer { adw_preferences_group_set_description(cast(group), footer.translated()) }
        return group
    }

    private func add(_ group: Widget?, to page: Widget?) {
        adw_preferences_page_add(cast(page), cast(group))
    }

    private func entryRow(
        _ field: ProfileEditor.Field, _ text: String, onChange: @escaping @MainActor (String) -> Void
    ) -> Widget? {
        let row = adw_entry_row_new()
        adw_preferences_row_set_title(cast(row), field.title.translated())
        gtk_editable_set_text(cast(row), text)
        help(field, row)
        on(row, "changed") { onChange(String(cString: gtk_editable_get_text(cast(row)))) }
        return row
    }

    private func switchRow(
        _ field: ProfileEditor.Field, _ isOn: Bool, onChange: @escaping @MainActor (Bool) -> Void
    ) -> Widget? {
        let row = adw_switch_row_new()
        adw_preferences_row_set_title(cast(row), field.title.translated())
        adw_switch_row_set_active(cast(row), isOn ? 1 : 0)
        help(field, row)
        on(row, "notify::active", with: { _ in onChange(adw_switch_row_get_active(cast(row)) != 0) })
        return row
    }

    private func comboRow<Value: Equatable>(
        _ field: ProfileEditor.Field, _ options: [(Value, String)], selected: Value,
        onChange: @escaping @MainActor (Value) -> Void
    ) -> Widget? {
        let choice = Choice(field: field, options, selected: selected, onChange: onChange)
        choices.append(choice)
        return choice.row
    }

    private func messageLabel(in group: Widget?) -> Widget? {
        let message = margins(label("", wraps: true), vertical: 4, horizontal: 12)
        gtk_widget_set_visible(message, 0)
        adw_preferences_group_add(cast(group), message)
        return message
    }

    private func noteLabel(_ text: String) -> Widget? {
        margins(label(text, "dim-label", wraps: true), vertical: 8, horizontal: 12)
    }
}

extension ProfileEditorDialog {
    /// What else can be done with a connection that is saved.
    fileprivate func savedConnectionGroup() -> Widget? {
        let group = adw_preferences_group_new()
        let duplicate = gtk_button_new_with_label(ProfileEditor.Action.duplicate.title.translated())
        self.duplicate = duplicate
        on(duplicate, "clicked") { [weak self] in self?.model.duplicateEdited() }  // another editor opens
        let delete = styled(
            gtk_button_new_with_label(ProfileEditor.Action.delete.title.translated()), "destructive-action")
        on(delete, "clicked") { [weak self] in
            guard let self, let profile = model.profiles.first(where: { $0.id == self.editor.id }) else { return }
            DeleteQuestion.ask(profile, over: cast(dialog)) { [weak self] confirmed in
                if confirmed { self?.model.delete(profile) }  // closes the editor
            }
        }
        adw_preferences_group_add(cast(group), box(GTK_ORIENTATION_HORIZONTAL, spacing: 12, [duplicate, delete]))
        return group
    }

    /// The display for full screen: shown as the editor decides, with the connected displays.
    fileprivate func showDisplays() {
        fullScreenDisplays?.replaceOptions(with: displayOptions(), selected: editor.fullScreenDisplay)
        gtk_widget_set_visible(
            fullScreenDisplays?.row, editor.showsFullScreenDisplay(connectedDisplays: displays.count) ? 1 : 0)
    }

    fileprivate func displayOptions() -> [(DisplayChoice?, String)] {
        [(nil, ProfileEditor.mainDisplay.translated())]
            + ConnectedDisplay.options(chosen: editor.fullScreenDisplay, among: displays).map {
                (Optional($0.choice), ProfileEditor.display($0).translated())
            }
    }
}

/// A choice among options (value and its title) in a combo row; a value not among them selects the
/// first. The options can change while it is shown (the certificates of a card inserted meanwhile).
@MainActor
private final class Choice<Value: Equatable> {
    let row: Widget?
    private let field: String
    private let titles: OpaquePointer?
    private var options: [(Value, String)]
    /// The options are being replaced: the selection GTK moves meanwhile is not the user's.
    private var replacing = false

    init(
        field: ProfileEditor.Field, _ options: [(Value, String)], selected: Value,
        onChange: @escaping @MainActor (Value) -> Void
    ) {
        self.options = options
        self.field = "\(field)"
        let titles = gtk_string_list_new(nil)
        self.titles = titles
        for option in options { gtk_string_list_append(titles, option.1) }
        let row = adw_combo_row_new()
        self.row = row
        adw_preferences_row_set_title(cast(row), field.title.translated())
        adw_combo_row_set_model(cast(row), cast(titles))
        g_object_unref(UnsafeMutableRawPointer(titles))  // the row keeps it
        select(selected)
        help(field, row)
        on(
            row, "notify::selected",
            with: { [weak self] _ in
                guard let self, !replacing else { return }
                let index = Int(adw_combo_row_get_selected(cast(row)))
                if self.options.indices.contains(index) { onChange(self.options[index].0) }
            })
    }

    func replaceOptions(with options: [(Value, String)], selected: Value) {
        guard !options.elementsEqual(self.options, by: { $0.0 == $1.0 && $0.1 == $1.1 }) else { return }
        replacing = true
        defer { replacing = false }
        let shown = guint(self.options.count)
        self.options = options
        var titles = options.map { strdup($0.1) } + [nil]
        defer { titles.forEach { free($0) } }
        titles.withUnsafeMutableBufferPointer { buffer in
            buffer.withMemoryRebound(to: UnsafePointer<CChar>?.self) {
                gtk_string_list_splice(self.titles, 0, shown, $0.baseAddress)
            }
        }
        select(selected)
    }

    /// The options always hold the editor's value (`ProfileEditor` adds one it does not offer); one
    /// missing is a bug, logged, and the editor keeps its value (not changed behind the user's back).
    private func select(_ value: Value) {
        let index = options.firstIndex { $0.0 == value }
        if index == nil { Self.logger.error("A choice does not offer the current value of \(public: field)") }
        adw_combo_row_set_selected(cast(row), guint(index ?? 0))
    }

    private static var logger: AppLogger { .standardError(category: "app") }
}

@MainActor
private func help(_ field: ProfileEditor.Field, _ row: Widget?) {
    if let help = field.help { gtk_widget_set_tooltip_text(row, help.translated()) }
}
