internal import CAdw
import DistantoKit
import Foundation

// What keeps the card from being used, under the connection's overview (as the macOS app's
// CardNoticeView): the card software missing (with its download), the card to insert again, the
// certificate expired or expiring soon, no card or no sign-in certificate.

extension MainWindow {
    /// `nil` when there is nothing to tell (`CardReadiness.needsNotice`).
    func cardNotice(_ readiness: CardReadiness) -> Widget? {
        if case .moduleProblem(let problem) = readiness { return moduleNotice(problem) }
        guard readiness.needsNotice else { return nil }
        var lines = [label(readiness.title.translated(), "heading", wraps: true)]
        if readiness == .noMiddleware {
            lines.append(middlewareDownloadLink())
        } else if let advice = readiness.advice {
            lines.append(label(advice.translated(), "dim-label", wraps: true))
        }
        return notice(icon: readiness.noticeIcon, readiness.tone, lines)
    }

    /// The card software a user most likely needs (`PKCS11ModuleLocator.knownMiddleware`), opened in
    /// the browser.
    func middlewareDownloadLink() -> Widget? {
        guard let url = PKCS11ModuleLocator.knownMiddleware.first?.downloadURL else { return nil }
        // Without the button's side padding: in line with the notice's text.
        let link = styled(
            gtk_link_button_new_with_label(url.absoluteString, CardReadiness.downloadMiddleware.translated()),
            "inline-link")
        gtk_widget_set_halign(link, GTK_ALIGN_START)
        return link
    }

    /// A notice: an icon in the tone's color (`nil`: a spinner, something is in progress) beside its
    /// lines, in a framed row.
    func notice(icon name: String?, _ tone: StatusTone, _ lines: [Widget?]) -> Widget? {
        let mark = name.map { icon($0, size: 24, tone.styleClass) } ?? spinner(size: 24)
        let text = box(GTK_ORIENTATION_VERTICAL, spacing: 4, lines)
        // One text (a heading alone, even wrapped) beside the icon's middle; more texts start at its top.
        let alignment = lines.compactMap { $0 }.count == 1 ? GTK_ALIGN_CENTER : GTK_ALIGN_START
        gtk_widget_set_valign(mark, alignment)
        gtk_widget_set_valign(text, alignment)
        gtk_widget_set_hexpand(text, 1)
        let row = gtk_list_box_row_new()
        gtk_list_box_row_set_activatable(cast(row), 0)
        gtk_list_box_row_set_child(
            cast(row),
            margins(box(GTK_ORIENTATION_HORIZONTAL, spacing: 12, [mark, text]), vertical: 12, horizontal: 14))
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
