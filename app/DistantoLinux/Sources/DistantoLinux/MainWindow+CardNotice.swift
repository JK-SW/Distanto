internal import CAdw
import DistantoKit
import Foundation

// What keeps the card from being used, under the connection's overview (as the macOS app's
// CardNoticeView): the card software missing or not reading the card, the card to insert again,
// the certificate expired or expiring soon, no card or no sign-in certificate.

extension MainWindow {
    /// `nil` when there is nothing to tell (`CardReadiness.needsNotice`).
    func cardNotice(_ readiness: CardReadiness) -> Widget? {
        if case .moduleProblem(let problem) = readiness { return moduleNotice(problem) }
        guard readiness.needsNotice else { return nil }
        var lines = [label(readiness.title.translated(), "heading", wraps: true)]
        if let advice = readiness.advice {
            lines.append(label(advice.translated(), "dim-label", wraps: true))
        }
        return notice(icon: readiness.noticeIcon, readiness.tone, lines)
    }

    /// A notice: an icon in the tone's color (`nil`: a spinner, something is in progress) beside its
    /// lines, in a framed row; `accessory` at the row's top right (a close button).
    func notice(icon name: String?, _ tone: StatusTone, _ lines: [Widget?], accessory: Widget? = nil) -> Widget? {
        let mark = name.map { icon($0, size: 24, tone.styleClass) } ?? spinner(size: 24)
        let text = box(GTK_ORIENTATION_VERTICAL, spacing: 4, lines)
        // One text (a heading alone, even wrapped) beside the icon's middle; more texts start at its top.
        let alignment = lines.compactMap { $0 }.count == 1 ? GTK_ALIGN_CENTER : GTK_ALIGN_START
        gtk_widget_set_valign(mark, alignment)
        gtk_widget_set_valign(text, alignment)
        gtk_widget_set_hexpand(text, 1)
        let row = gtk_list_box_row_new()
        gtk_list_box_row_set_activatable(cast(row), 0)
        let content = box(GTK_ORIENTATION_HORIZONTAL, spacing: 12, [mark, text, accessory])
        gtk_list_box_row_set_child(cast(row), margins(content, vertical: 12, horizontal: 14))
        let notice = styled(gtk_list_box_new(), "boxed-list")
        gtk_list_box_set_selection_mode(cast(notice), GTK_SELECTION_NONE)
        gtk_list_box_append(cast(notice), row)
        return notice
    }
}

extension CardReadiness {
    /// The notice's icon (the macOS app's symbols, from the desktop's icon theme).
    var noticeIcon: String {
        switch self {
        case .ready, .expired: "x-office-calendar-symbolic"
        case .noCard: "distanto-card-symbolic"
        default: "dialog-warning-symbolic"
        }
    }
}
