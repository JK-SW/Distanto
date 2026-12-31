internal import CAdw
import DistantoKit
import Foundation
import Observation

/// The log of the last connection, as the macOS app's log window: the important events in words
/// (by default) or the client's own lines (Details; harmless ones dimmed), following the end as
/// lines come; Copy Log copies what is shown. It stays (hidden) once opened, with its choice.
@MainActor
final class ConnectionLogWindow {
    let model: AppModel
    private(set) var window: Widget?
    private var stack: Widget?
    private var events: Widget?
    private var details: Widget?
    private var empty: Widget?
    private var copy: Widget?
    private var save: Widget?
    private var eventsScroll: Widget?
    private var detailsScroll: Widget?
    /// The end of the details (where new lines go, and where the view follows them).
    private var endMark: UnsafeMutablePointer<GtkTextMark>?
    private var importantOnly: Bool
    /// What the lists show: updated only when it changed (the details: only the new lines added).
    private var drawnEvents: [ConnectionLog.Entry] = []
    private var drawnLines: ClosedRange<Int>?
    /// The connection whose log they are.
    private var drawnConnection: UUID?

    init(model: AppModel) {
        self.model = model
        importantOnly = LinuxPaths.preferences.object(forKey: LogWindow.importantOnlyKey) as? Bool ?? true
    }

    /// `parent`: Distanto's window when opened from it; `nil` from the remote desktop (the
    /// connection bar): then on its own, else GNOME raises Distanto's window with it and gives it
    /// the focus once the log is closed, instead of the remote desktop.
    func present(over parent: Widget?) {
        if let window {
            gtk_window_set_transient_for(cast(window), cast(parent))
            gtk_window_present(cast(window))
            return
        }
        let window = adw_window_new()
        self.window = window
        gtk_window_set_default_size(cast(window), 760, 520)
        gtk_window_set_hide_on_close(cast(window), 1)
        // Not destroyed with the main window (it would be gone under this one): hidden, it stays.
        if let parent { gtk_window_set_transient_for(cast(window), cast(parent)) }

        let toolbar = adw_toolbar_view_new()
        adw_toolbar_view_add_top_bar(cast(toolbar), header())
        adw_toolbar_view_set_content(cast(toolbar), body())
        adw_window_set_content(cast(window), toolbar)
        if let manager = adw_style_manager_get_default() {
            on(UnsafeMutablePointer<GObject>(manager), "notify::dark", with: { [weak self] _ in self?.colorTags() })
        }
        colorTags()
        update()
        gtk_window_present(cast(window))
        #if DEBUG
            Screenshot.scheduleIfAsked(of: window, model: nil, variable: "DISTANTO_LOG_SCREENSHOT")
        #endif
    }

    // MARK: - Building

    private func header() -> Widget? {
        let header = adw_header_bar_new()
        let important = gtk_toggle_button_new_with_label(LogWindow.important.translated())
        let details = gtk_toggle_button_new_with_label(LogWindow.details.translated())
        gtk_toggle_button_set_group(cast(details), cast(important))
        gtk_toggle_button_set_active(cast(importantOnly ? important : details), 1)
        on(important, "toggled") { [weak self] in
            self?.show(importantOnly: gtk_toggle_button_get_active(cast(important)) != 0)
        }
        let choice = styled(box(GTK_ORIENTATION_HORIZONTAL, spacing: 0, [important, details]), "linked")
        gtk_widget_set_tooltip_text(choice, LogWindow.showHelp.translated())
        adw_header_bar_set_title_widget(cast(header), choice)

        let copy = gtk_button_new_from_icon_name("edit-copy-symbolic")
        self.copy = copy
        gtk_widget_set_tooltip_text(copy, LogWindow.copyHelp.translated())
        on(copy, "clicked") { [weak self] in self?.copyLog() }
        let save = gtk_button_new_from_icon_name("document-save-symbolic")
        self.save = save
        gtk_widget_set_tooltip_text(save, LogWindow.saveHelp.translated())
        on(save, "clicked") { [weak self] in self?.chooseSaveFile() }
        adw_header_bar_pack_end(cast(header), save)
        adw_header_bar_pack_end(cast(header), copy)
        return header
    }

    private func body() -> Widget? {
        let events = gtk_list_box_new()
        self.events = events
        gtk_list_box_set_selection_mode(cast(events), GTK_SELECTION_NONE)
        gtk_widget_add_css_class(events, "background")
        let details = gtk_text_view_new()
        self.details = details
        gtk_text_view_set_editable(cast(details), 0)
        gtk_text_view_set_cursor_visible(cast(details), 0)
        gtk_text_view_set_monospace(cast(details), 1)
        gtk_widget_add_css_class(details, "caption")
        gtk_text_view_set_left_margin(cast(details), 8)
        gtk_text_view_set_right_margin(cast(details), 8)
        gtk_text_view_set_top_margin(cast(details), 8)
        gtk_text_view_set_bottom_margin(cast(details), 8)
        let empty = adw_status_page_new()
        self.empty = empty
        adw_status_page_set_icon_name(cast(empty), "text-x-generic-symbolic")

        let stack = gtk_stack_new()
        self.stack = stack
        eventsScroll = scrolled(margins(events, vertical: 6, horizontal: 8))
        detailsScroll = scrolled(details)
        gtk_stack_add_named(cast(stack), eventsScroll, "events")
        gtk_stack_add_named(cast(stack), detailsScroll, "details")
        gtk_stack_add_named(cast(stack), empty, "empty")
        return stack
    }

    private func scrolled(_ child: Widget?) -> Widget? {
        let scrolled = gtk_scrolled_window_new()
        gtk_scrolled_window_set_child(cast(scrolled), child)
        gtk_widget_set_vexpand(scrolled, 1)
        return scrolled
    }

    /// The view shows its end (or nothing to scroll yet): new lines keep it there. Scrolled up by
    /// the user, it stays where it is.
    private func showsEnd(_ scrolled: Widget?) -> Bool {
        guard let adjustment = gtk_scrolled_window_get_vadjustment(cast(scrolled)) else { return true }
        let end = gtk_adjustment_get_upper(adjustment) - gtk_adjustment_get_page_size(adjustment)
        return gtk_adjustment_get_value(adjustment) >= end - 1
    }

    /// To the end once the new rows are laid out.
    private func scrollToEnd(_ scrolled: Widget?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard let adjustment = gtk_scrolled_window_get_vadjustment(cast(scrolled)) else { return }
            gtk_adjustment_set_value(
                adjustment, gtk_adjustment_get_upper(adjustment) - gtk_adjustment_get_page_size(adjustment))
        }
    }

    // MARK: - Drawing what the session says

    /// The current tracking: one drawn again after the view changed (it reads other things) is
    /// left to end.
    private var tracking = 0

    private func update() {
        tracking += 1
        let current = tracking
        withObservationTracking {
            draw()
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.tracking == current else { return }
                self.update()
            }
        }
    }

    private func draw() {
        let session = model.session
        let entries = session.eventEntries
        let hasLog = session.hasLog
        let connection = model.selectedProfile
        gtk_window_set_title(
            cast(window), LogWindow.windowTitle(LogWindow.title.translated(), connection: connection?.name))
        if drawnConnection != connection?.id {
            drawnConnection = connection?.id
            drawnLines = nil  // the lines of each log are numbered from the start
        }
        if importantOnly {
            if entries != drawnEvents {
                let follow = showsEnd(eventsScroll)
                drawEvents(entries)
                if follow { scrollToEnd(eventsScroll) }
            }
        } else {
            _ = session.logRevision
            let follow = showsEnd(detailsScroll)
            if drawDetails(session.log.lines), follow, let endMark {
                gtk_text_view_scroll_to_mark(cast(details), endMark, 0, 0, 0, 1)
            }
        }
        let page = LogWindow.page(importantOnly: importantOnly, hasLog: hasLog, hasEvents: !entries.isEmpty)
        if let empty = page.emptyText {
            adw_status_page_set_title(cast(self.empty), empty.title.translated())
            adw_status_page_set_description(cast(self.empty), empty.detail.translated())
        }
        gtk_stack_set_visible_child_name(
            cast(stack), page == .events ? "events" : page == .details ? "details" : "empty")
        let copyable = LogWindow.canCopy(
            importantOnly: importantOnly, hasLog: hasLog, hasEvents: !entries.isEmpty,
            hasLogFile: session.logFileURL != nil)
        gtk_widget_set_sensitive(copy, copyable ? 1 : 0)
        let savable = LogWindow.canSave(
            hasLog: hasLog, hasEvents: !entries.isEmpty, hasLogFile: session.logFileURL != nil)
        gtk_widget_set_sensitive(save, savable ? 1 : 0)
    }

    private func show(importantOnly: Bool) {
        guard importantOnly != self.importantOnly else { return }
        self.importantOnly = importantOnly
        LinuxPaths.preferences.set(importantOnly, forKey: LogWindow.importantOnlyKey)
        update()
        // The other view shows the end of what happened.
        if importantOnly {
            scrollToEnd(eventsScroll)
        } else if let endMark {
            gtk_text_view_scroll_to_mark(cast(details), endMark, 0, 0, 0, 1)
        }
    }

    /// The important events: an icon, the time and a sentence.
    private func drawEvents(_ entries: [ConnectionLog.Entry]) {
        // New events are added; a new connection (other events) starts the list again.
        let added = LogWindow.newEntries(shown: drawnEvents, now: entries)
        if added == nil { gtk_list_box_remove_all(cast(events)) }
        for entry in added ?? entries[...] {
            gtk_list_box_append(cast(events), row(entry))
        }
        drawnEvents = entries
    }

    private func row(_ entry: ConnectionLog.Entry) -> Widget? {
        let severity = entry.event.severity
        let (name, style) =
            switch severity {
            case .info: ("dialog-information-symbolic", "dim-label")
            case .warning: ("dialog-warning-symbolic", "warning")
            case .error: ("dialog-error-symbolic", "error")
            }
        let mark = icon(name, style)
        gtk_widget_set_tooltip_text(mark, severity.label.translated())
        gtk_widget_set_valign(mark, GTK_ALIGN_START)
        let time = label(entry.time, "dim-label", "numeric")
        gtk_widget_set_valign(time, GTK_ALIGN_START)
        let message: Widget?
        if case .unknown(let text, _) = entry.event {
            message = label(text, "monospace", "caption", wraps: true)
        } else {
            message = label(entry.event.message(locale: Texts.locale)?.translated() ?? "", wraps: true)
        }
        if severity != .info { gtk_widget_add_css_class(message, style) }
        gtk_label_set_selectable(cast(message), 1)
        gtk_widget_set_hexpand(message, 1)
        let row = box(GTK_ORIENTATION_HORIZONTAL, spacing: 6, [mark, time, message])
        return margins(row, vertical: 2, horizontal: 0)
    }

    /// The client's lines; only those added since are inserted (a new connection or old lines
    /// dropped: all again).
    /// - Returns: lines were inserted.
    private func drawDetails(_ lines: [LogBuffer.Line]) -> Bool {
        guard let buffer = gtk_text_view_get_buffer(cast(details)) else { return false }
        let added: ArraySlice<LogBuffer.Line>
        if let change = LogWindow.lineChange(shown: drawnLines, now: lines) {
            // The oldest lines dropped: removed from the start (the rest and the scroll position stay).
            if change.dropped > 0 {
                var start = GtkTextIter()
                var kept = GtkTextIter()
                gtk_text_buffer_get_start_iter(buffer, &start)
                if gtk_text_buffer_get_iter_at_line(buffer, &kept, Int32(change.dropped)) == 0 {
                    gtk_text_buffer_get_end_iter(buffer, &kept)  // all of them
                }
                gtk_text_buffer_delete(buffer, &start, &kept)
            }
            added = change.added
        } else {
            gtk_text_buffer_set_text(buffer, "", 0)
            added = lines[...]
        }
        for line in added {
            var end = GtkTextIter()
            gtk_text_buffer_get_end_iter(buffer, &end)
            let start = gtk_text_iter_get_offset(&end)
            let prefix = gtk_text_buffer_get_char_count(buffer) > 0 ? "\n" : ""
            gtk_text_buffer_insert(buffer, &end, prefix + line.text, -1)
            guard let tag = Self.tag(of: line.kind) else { continue }
            var from = GtkTextIter()
            var through = GtkTextIter()
            gtk_text_buffer_get_iter_at_offset(buffer, &from, start)
            gtk_text_buffer_get_end_iter(buffer, &through)
            gtk_text_buffer_apply_tag_by_name(buffer, tag, &from, &through)
        }
        drawnLines = lines.first.map { $0.id...(lines.last?.id ?? $0.id) }
        if endMark == nil {
            var end = GtkTextIter()
            gtk_text_buffer_get_end_iter(buffer, &end)
            endMark = gtk_text_buffer_create_mark(buffer, "end", &end, 0)  // moves with the text inserted at it
        }
        return !added.isEmpty
    }

    private static func tag(of kind: LogLineKind) -> String? {
        switch kind {
        case .normal: nil
        case .harmless: "harmless"
        case .warning: "warning"
        case .error: "error"
        }
    }

    /// The colors of the details' lines, as Adwaita's in the light or dark style.
    private func colorTags() {
        guard let buffer = gtk_text_view_get_buffer(cast(details)), let table = gtk_text_buffer_get_tag_table(buffer)
        else { return }
        let dark = adw_style_manager_get_dark(adw_style_manager_get_default()) != 0
        let colors = [
            ("harmless", dark ? "rgba(255,255,255,0.55)" : "rgba(0,0,0,0.55)"),
            ("warning", dark ? "#f8e45c" : "#9c6e03"),
            ("error", dark ? "#ff7b63" : "#c01c28"),
        ]
        for (name, color) in colors {
            let tag =
                gtk_text_tag_table_lookup(table, name)
                ?? {
                    let tag = gtk_text_tag_new(name)
                    gtk_text_tag_table_add(table, tag)
                    g_object_unref(tag)
                    return tag
                }()
            var rgba = GdkRGBA()
            gdk_rgba_parse(&rgba, color)
            setColor(tag, rgba)
        }
    }

    // MARK: - Copy Log

    /// Copies what is shown: the important messages as text, or the whole log as the client wrote it.
    private func copyLog() {
        let session = model.session
        let clipboard = gtk_widget_get_clipboard(window)
        if importantOnly {
            let text = LogWindow.importantText(session.eventEntries) {
                $0.message(locale: Texts.locale)?.translated()
            }
            gdk_clipboard_set_text(clipboard, text)
            return
        }
        let (file, lines) = (session.logFileURL, session.log.texts)
        let address = Int(bitPattern: clipboard)
        Task {
            // Bytes that are not UTF-8 (e.g. a device name) are replaced, the rest is kept: on purpose
            // not the failable initializer, which would drop the whole log.
            // swiftlint:disable:next optional_data_string_conversion
            let text = String(decoding: await LogWindow.wholeLog(file: file, lines: lines), as: UTF8.self)
            gdk_clipboard_set_text(OpaquePointer(bitPattern: address), text)
        }
    }
}

/// `foreground-rgba` of a text tag (`g_object_set` takes variable arguments, which Swift cannot pass).
@MainActor
private func setColor(_ tag: UnsafeMutablePointer<GtkTextTag>?, _ color: GdkRGBA) {
    var color = color
    var value = GValue()
    g_value_init(&value, gdk_rgba_get_type())
    g_value_set_boxed(&value, &color)
    g_object_set_property(UnsafeMutablePointer(OpaquePointer(tag)), "foreground-rgba", &value)
    g_value_unset(&value)
}
