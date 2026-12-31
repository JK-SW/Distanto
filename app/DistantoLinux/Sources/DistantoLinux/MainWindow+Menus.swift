internal import CAdw
import DistantoKit
import Foundation
import Observation

// The menus a right click (or the Menu key) opens in the list of connections: the macOS app's; the editor and the
// question they open.

extension MainWindow {
    func openMenus(in list: Widget?) {
        onSecondaryClick(list) { [weak self] x, y in
            guard let self else { return }
            let row = gtk_list_box_get_row_at_y(cast(list), Int32(y))
            openMenu(of: row, at: GdkRectangle(x: Int32(x), y: Int32(y), width: 1, height: 1))
        }
        onMenuKey(list) { [weak self] in
            guard let self, let row = gtk_list_box_get_selected_row(cast(list)) else { return }
            var bounds = graphene_rect_t()
            _ = gtk_widget_compute_bounds(cast(row), list, &bounds)
            let (width, bottom) = (bounds.size.width, bounds.origin.y + bounds.size.height)
            openMenu(of: row, at: GdkRectangle(x: Int32(width / 2), y: Int32(bottom) - 1, width: 1, height: 1))
        }
    }

    /// The connection's menu; without a row that of the space below them.
    func openMenu(of row: UnsafeMutablePointer<GtkListBoxRow>?, at point: GdkRectangle) {
        let menu = ContextMenu()
        if let row {
            let index = Int(gtk_list_box_row_get_index(row))
            guard listed.indices.contains(index) else { return }
            let id = listed[index].id
            for section in model.menu(of: id) {
                menu.addSection(
                    section.map { item in
                        .init(
                            name: item.command.rawValue, title: item.command.title, isEnabled: item.isEnabled
                        ) { [weak self] in
                            self?.model.perform(item.command, on: id)
                            // In a narrow window its own page: the steps, or why it cannot connect.
                            if item.command == .connect { self?.showConnectionPage() }
                        }
                    })
            }
        } else {
            menu.addSection(
                ConnectionMenu.background.map { command in
                    .init(name: "\(command)", title: command.title, isEnabled: true) { [weak self] in
                        if command == .importRDPFile { self?.chooseRDPFile() } else { self?.model.beginNewProfile() }
                    }
                })
        }
        menu.open(over: list, at: point)
    }

    /// The editor opens when the model has one (`AppModel.editing`) and closes when it is done.
    /// Only that is followed here: the dialog follows its fields itself, and building it reads them
    /// outside this tracking (else every key typed in it would draw the window again).
    func followEditor() {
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

    /// Delete was chosen in a connection's menu; the question closes when it is withdrawn (a file was
    /// opened from outside: `AppModel.askingToDelete`).
    func showDeleteQuestion() {
        let asked = model.askingToDelete  // read each time: only then its changes draw again
        if let deleteQuestion {
            if asked == nil { adw_dialog_close(deleteQuestion) }  // answers: not confirmed
        } else if let asked {
            deleteQuestion = DeleteQuestion.ask(asked, over: window) { [weak self] confirmed in
                guard let self else { return }
                deleteQuestion = nil
                if confirmed { model.confirmDeletion() } else { model.askingToDelete = nil }
            }
        }
    }
}

/// Asks before a connection is deleted (from its menu or its editor).
@MainActor
enum DeleteQuestion {
    private static let delete = "delete"

    @discardableResult
    static func ask(
        _ profile: ConnectionProfile, over parent: Widget?, _ answer: @escaping @MainActor (Bool) -> Void
    ) -> UnsafeMutablePointer<AdwDialog>? {
        let question = adw_alert_dialog_new(ProfileEditor.deleteQuestion(profile).translated(), nil)
        adw_alert_dialog_add_response(cast(question), "cancel", ProfileEditor.Action.cancel.title.translated())
        adw_alert_dialog_add_response(cast(question), delete, ProfileEditor.Action.confirmDelete.title.translated())
        adw_alert_dialog_set_response_appearance(cast(question), delete, ADW_RESPONSE_DESTRUCTIVE)
        adw_alert_dialog_set_close_response(cast(question), "cancel")
        on(
            question, "response",
            with: { response in
                answer(response.map { String(cString: $0.assumingMemoryBound(to: CChar.self)) } == delete)
            })
        adw_dialog_present(cast(question), parent)
        return cast(question)
    }
}

/// A menu at the pointer, made each time it opens.
@MainActor
private final class ContextMenu {
    struct Item {
        let name: String
        let title: LocalizedText
        let isEnabled: Bool
        let action: @MainActor () -> Void
    }

    private let menu = g_menu_new()
    private let actions = g_simple_action_group_new()

    func addSection(_ items: [Item]) {
        let section = g_menu_new()
        for item in items {
            let action = g_simple_action_new(item.name, nil)
            g_simple_action_set_enabled(action, item.isEnabled ? 1 : 0)
            on(UnsafeMutablePointer<GObject>(action), "activate", with: { _ in item.action() })
            g_action_map_add_action(OpaquePointer(actions), action)
            g_object_unref(UnsafeMutableRawPointer(action))
            g_menu_append(section, item.title.translated(), "connection.\(item.name)")
        }
        g_menu_append_section(menu, nil, UnsafeMutableRawPointer(section)?.assumingMemoryBound(to: GMenuModel.self))
        g_object_unref(UnsafeMutableRawPointer(section))
    }

    /// Opens at the point of the list. The popover belongs to the box around the list until it closed: a
    /// list box cannot remove a child that is no row, clearing or closing it would never end.
    func open(over list: Widget?, at point: GdkRectangle) {
        let holder = gtk_widget_get_ancestor(list, gtk_box_get_type())
        var (inList, inHolder) = (graphene_point_t(x: Float(point.x), y: Float(point.y)), graphene_point_t())
        guard let holder, gtk_widget_compute_point(list, holder, &inList, &inHolder) != 0 else { return }
        let popover = gtk_popover_menu_new_from_model(
            UnsafeMutableRawPointer(menu)?.assumingMemoryBound(to: GMenuModel.self))
        g_object_unref(UnsafeMutableRawPointer(menu))
        gtk_widget_insert_action_group(popover, "connection", OpaquePointer(actions))
        g_object_unref(UnsafeMutableRawPointer(actions))
        gtk_widget_set_parent(popover, holder)
        g_object_ref(UnsafeMutableRawPointer(popover))  // the window may close first; given back in "closed"
        gtk_popover_set_has_arrow(cast(popover), 0)
        gtk_widget_set_halign(popover, GTK_ALIGN_START)
        var point = point
        (point.x, point.y) = (Int32(inHolder.x), Int32(inHolder.y))
        gtk_popover_set_pointing_to(cast(popover), &point)
        // The chosen item's action runs only after the popover closed: it is removed later.
        on(popover, "closed") {
            Task { @MainActor in
                if gtk_widget_get_parent(popover) != nil { gtk_widget_unparent(popover) }
                g_object_unref(UnsafeMutableRawPointer(popover))
            }
        }
        // GTK adds the separators of the sections only when idle: opened right away, the menu would be
        // too short for its last item.
        whenIdle {
            if gtk_widget_get_parent(popover) != nil { gtk_popover_popup(cast(popover)) }
        }
    }
}
