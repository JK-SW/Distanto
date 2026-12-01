internal import CAdw
import DistantoKit
import Foundation

// The main window's welcome page and the import of an .rdp file.

extension MainWindow {
    // MARK: - Welcome (no connection yet)

    func welcome(_ card: Welcome.CardStep, problem: ModuleProblem?) -> Widget? {
        let title = label(Welcome.title.translated(), "title-1", xalign: 0.5)
        let subtitle = label(Welcome.subtitle.translated(), "title-3", "dim-label", xalign: 0.5, wraps: true)
        var cardLines = [label(card.title.translated(), "heading", wraps: true)]
        if let detail = card.detail {
            cardLines.append(label(detail.translated(), card.detailIsWarning ? "warning" : "dim-label", wraps: true))
        }
        if card.offersMiddlewareDownload {
            cardLines.append(middlewareDownloadLink())
        } else if let advice = card.advice {
            cardLines.append(label(advice.translated(), "dim-label", wraps: true))
        }
        let steps = styled(gtk_list_box_new(), "boxed-list")
        gtk_list_box_set_selection_mode(cast(steps), GTK_SELECTION_NONE)
        gtk_list_box_append(cast(steps), step(1, cardLines))
        gtk_list_box_append(
            cast(steps),
            step(
                2,
                [
                    label(Welcome.setUpStep.translated(), "heading", wraps: true),
                    label(Welcome.setUpStepDetail.translated(), "dim-label", wraps: true),
                ]))
        let setUp = styled(gtk_button_new_with_label(Welcome.setUp.translated()), "suggested-action", "pill")
        gtk_widget_set_halign(setUp, GTK_ALIGN_CENTER)
        on(setUp, "clicked") { [weak self] in self?.model.beginNewProfile() }
        let importFile = styled(gtk_button_new_with_label(ConnectionCommand.importRDPFile.title.translated()), "flat")
        gtk_widget_set_halign(importFile, GTK_ALIGN_CENTER)
        on(importFile, "clicked") { [weak self] in self?.chooseRDPFile() }
        return centered(
            [
                icon("computer-symbolic", size: 96, "accent"),
                box(GTK_ORIENTATION_VERTICAL, spacing: 8, [title, subtitle]), steps,
            ]
                + [problem.map(moduleNotice)].compactMap(\.self)
                + [box(GTK_ORIENTATION_VERTICAL, spacing: 6, [setUp, importFile])])
    }

    private func step(_ number: Int, _ lines: [Widget?]) -> Widget? {
        let mark = label("\(number)", "accent", "heading", xalign: 0.5)
        gtk_widget_set_size_request(mark, 24, -1)
        gtk_widget_set_valign(mark, GTK_ALIGN_START)
        let row = gtk_list_box_row_new()
        gtk_list_box_row_set_activatable(cast(row), 0)
        let text = box(GTK_ORIENTATION_VERTICAL, spacing: 2, lines)
        gtk_widget_set_hexpand(text, 1)
        gtk_list_box_row_set_child(
            cast(row),
            margins(box(GTK_ORIENTATION_HORIZONTAL, spacing: 12, [mark, text]), vertical: 10, horizontal: 14))
        return row
    }

    // MARK: - Importing an .rdp file

    /// The file is read into the editor, where the user checks it and saves (`AppModel.importRDP`).
    func chooseRDPFile() {
        guard !model.isBusy else { return }
        let dialog = gtk_file_dialog_new()
        let filter = gtk_file_filter_new()
        gtk_file_filter_set_name(filter, ConnectionList.rdpFiles.translated())
        gtk_file_filter_add_suffix(filter, "rdp")  // also .RDP from Windows
        let filters = g_list_store_new(gtk_file_filter_get_type())
        g_list_store_append(filters, UnsafeMutableRawPointer(filter))
        gtk_file_dialog_set_filters(dialog, filters)
        gtk_file_dialog_set_default_filter(dialog, filter)
        let chosen = Unmanaged.passRetained(
            FileChoice { [weak self] choice in
                switch choice {
                case .local(let url): self?.model.importRDP(from: url)
                case .notLocal(let name): self?.model.cannotImportRDP(named: name)
                }
            })
        // The dialog keeps itself (and its filters) until it answers.
        gtk_file_dialog_open(dialog, cast(window), nil, fileChosen, chosen.toOpaque())
        g_object_unref(UnsafeMutableRawPointer(filters))
        g_object_unref(UnsafeMutableRawPointer(filter))
        g_object_unref(UnsafeMutableRawPointer(dialog))
    }
}

/// What happens with the file chosen in a file dialog (kept until the dialog answers).
private final class FileChoice {
    enum Chosen {
        case local(URL)
        /// A file without a local path (e.g. in a network location), by its name.
        case notLocal(String)
    }

    let action: @MainActor (Chosen) -> Void
    init(_ action: @escaping @MainActor (Chosen) -> Void) { self.action = action }
}

private let fileChosen: GAsyncReadyCallback = { source, result, data in
    var error: UnsafeMutablePointer<GError>?
    let file = gtk_file_dialog_open_finish(OpaquePointer(source), result, &error)
    var chosen: FileChoice.Chosen?
    if let file {
        if let path = g_file_get_path(file) {
            chosen = .local(URL(filePath: String(cString: path)))
            g_free(path)
        } else if let name = g_file_get_basename(file) {
            chosen = .notLocal(String(cString: name))
            g_free(name)
        } else {
            chosen = .notLocal("")
        }
        g_object_unref(UnsafeMutableRawPointer(file))
    }
    if let error { g_error_free(error) }  // cancelled
    let choice = Int(bitPattern: data)
    MainActor.assumeIsolated {
        guard let data = UnsafeMutableRawPointer(bitPattern: choice) else { return }
        let action = Unmanaged<FileChoice>.fromOpaque(data).takeRetainedValue().action
        if let chosen { action(chosen) }
    }
}
