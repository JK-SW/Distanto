internal import CAdw
import DistantoKit
import Foundation

// The selected connection, as the macOS app's ConnectView shows it: its overview, the session and
// the other notices, then its button. The session: the steps of an attempt, connected,
// reconnecting, stopping, a failure with its advice and action. The others: a connection without a
// gateway, the gateway not answering, the card, the offer to support the author.

extension MainWindow {
    /// The selected connection, as the macOS app's ConnectView shows it.
    struct Detail: Equatable {
        var profile: ConnectionProfile
        /// The overview and the notices (DistantoKit decides which).
        var content: ConnectionDetailContent
        /// The overview's rows, when it is shown.
        var summary: ConnectionSummary?
        var button: SessionButton
        var enabled: Bool
        /// What a failure's advice and action depend on; only with a failure (else every change in
        /// it would draw the steps again).
        var failureContext: FailureContext?
    }

    func detail(_ shown: Detail) -> Widget? {
        let profile = shown.profile
        let names = box(
            GTK_ORIENTATION_VERTICAL, spacing: 4,
            [label(profile.name, "title-1"), label(profile.computer.description, "title-3", "dim-label")])
        gtk_widget_set_valign(names, GTK_ALIGN_CENTER)
        let header = box(
            GTK_ORIENTATION_HORIZONTAL, spacing: 20, [icon("computer-symbolic", size: 76, "accent"), names])
        gtk_widget_set_halign(header, GTK_ALIGN_CENTER)

        var overview: Widget?
        if let summary = shown.summary {
            overview = styled(gtk_list_box_new(), "boxed-list")
            gtk_list_box_set_selection_mode(cast(overview), GTK_SELECTION_NONE)
            for row in summary.rows { gtk_list_box_append(cast(overview), overviewRow(row)) }
        }
        let content = shown.content
        let notices: [Widget?] = [
            content.missingGateway ? missingGatewayNotice(profile) : nil,
            content.session.flatMap { sessionStatus($0, context: shown.failureContext ?? FailureContext()) },
            content.gatewayUnreachable ? gatewayNotice() : nil,
            content.card.flatMap(cardNotice),
            content.donationOffer ? donationOffer() : nil,
        ].filter { $0 != nil }
        return centered(
            [header, overview].filter { $0 != nil }
                + (notices.isEmpty ? [] : [box(GTK_ORIENTATION_VERTICAL, spacing: 10, notices)])
                + [connectButton(shown.button, enabled: shown.enabled)])
    }

    func sessionStatus(_ status: SessionStatus, context: FailureContext) -> Widget? {
        switch status {
        case .steps(let current):
            return connectionSteps(current)
        case .connected:
            let mark = icon("emblem-ok-symbolic", size: 20, "success")
            let title = label(SessionStatus.connectedTitle.translated(), "title-4")
            let line = box(GTK_ORIENTATION_HORIZONTAL, spacing: 8, [mark, title])
            gtk_widget_set_halign(line, GTK_ALIGN_CENTER)
            return line
        case .stopping, .reconnecting:
            let title = status.title?.translated() ?? ""
            return notice(icon: nil, status.tone, [label(title, "heading", wraps: true)])
        case .failed(let failure):
            return failureNotice(failure, context: context)
        }
    }

    /// The steps of an attempt, the current one with a spinner and its hint.
    private func connectionSteps(_ current: ConnectionStep) -> Widget? {
        let rows = ConnectionStep.allCases.map { step -> Widget? in
            let state = step.state(current: current)
            let mark: Widget? =
                switch state {
                case .done: icon("emblem-ok-symbolic", "success")
                case .inProgress: spinner()
                case .waiting: icon("radio-symbolic", "dim-label")
                }
            gtk_widget_set_valign(mark, GTK_ALIGN_START)
            let title = label(step.title.translated(), state == .inProgress ? "heading" : "body", wraps: true)
            if state == .done { gtk_widget_add_css_class(title, "dim-label") }
            if let value = state.accessibilityValue { setAccessibleDescription(title, value.translated()) }
            var lines = [title]
            if state == .inProgress, let hint = step.hint {
                lines.append(label(hint.translated(), "dim-label", wraps: true))
            }
            let text = box(GTK_ORIENTATION_VERTICAL, spacing: 2, lines)
            gtk_widget_set_hexpand(text, 1)
            let row = box(GTK_ORIENTATION_HORIZONTAL, spacing: 10, [mark, text])
            if state == .waiting { gtk_widget_set_opacity(row, 0.55) }
            return row
        }
        let steps = box(GTK_ORIENTATION_VERTICAL, spacing: 10, rows)
        gtk_widget_set_halign(steps, GTK_ALIGN_CENTER)
        return steps
    }

    /// A failed connection: the shared title, advice and action (DistantoKit).
    private func failureNotice(_ failure: SessionFailure, context: FailureContext) -> Widget? {
        var lines = [
            label(failure.title.translated(), "heading", wraps: true),
            label(failure.advice(context).translated(), "dim-label", wraps: true),
        ]
        if let action = failure.action(context) {
            let button = gtk_button_new_with_label(action.title.translated())
            gtk_widget_set_halign(button, GTK_ALIGN_START)
            on(button, "clicked") { [weak self] in self?.perform(action) }
            noticeButtons.append(button)
            lines.append(button)
        }
        return notice(icon: failure.symbol.iconName, failure.tone, lines)
    }

    private func perform(_ action: FailureAction) {
        guard !model.isBusy else { return }
        switch action {
        case .trustNewComputerCertificate: model.trustNewComputerCertificate()
        case .connectWithWeakerSecurity: model.connectWithWeakerSecurity()
        case .tryNLAAgain: model.tryNLAAgain()
        }
    }

    /// A connection saved by an older version without a gateway: Distanto connects only through one.
    func missingGatewayNotice(_ profile: ConnectionProfile) -> Widget? {
        let notice = ConnectionNotice.missingGateway
        var lines = [label(notice.title.translated(), "heading", wraps: true)]
        if let message = notice.message {
            lines.append(label(message.translated(), "dim-label", wraps: true))
        }
        let edit = gtk_button_new_with_label(ConnectionCommand.editConnection.title.translated())
        gtk_widget_set_halign(edit, GTK_ALIGN_START)
        on(edit, "clicked") { [weak self] in self?.model.beginEditing(profile) }
        noticeButtons.append(edit)
        lines.append(edit)
        return self.notice(icon: "security-medium-symbolic", notice.tone, lines)
    }

    /// The gateway did not answer the check while idle.
    func gatewayNotice() -> Widget? {
        let notice = ConnectionNotice.gatewayUnreachable
        return self.notice(
            icon: "network-offline-symbolic", notice.tone, [label(notice.title.translated(), "heading", wraps: true)])
    }

    /// The one-time, unobtrusive offer to support the author (`DonationPrompt`).
    func donationOffer() -> Widget? {
        let heart = icon("emblem-favorite-symbolic", size: 24, "error")
        gtk_widget_set_valign(heart, GTK_ALIGN_CENTER)
        let support = styled(gtk_button_new_with_label(DonationOffer.support.translated()), "flat")
        gtk_widget_set_halign(support, GTK_ALIGN_START)
        on(support, "clicked") { [weak self] in self?.model.finishDonationOffer(openingPage: true) }
        let text = box(
            GTK_ORIENTATION_VERTICAL, spacing: 4, [label(DonationOffer.message.translated(), wraps: true), support])
        gtk_widget_set_hexpand(text, 1)
        let close = styled(gtk_button_new_from_icon_name("window-close-symbolic"), "flat", "circular")
        gtk_widget_set_tooltip_text(close, DonationOffer.close.translated())
        gtk_widget_set_valign(close, GTK_ALIGN_START)
        on(close, "clicked") { [weak self] in self?.model.finishDonationOffer(openingPage: false) }
        let offer = margins(
            box(GTK_ORIENTATION_HORIZONTAL, spacing: 12, [heart, text, close]), vertical: 10, horizontal: 12)
        return styled(offer, "card")
    }
}

extension FailureSymbol {
    /// The macOS app's symbols, from the desktop's icon theme.
    var iconName: String {
        switch self {
        case .untrusted: "security-low-symbolic"
        case .weakerSecurity: "security-medium-symbolic"
        case .account: "avatar-default-symbolic"
        case .time: "alarm-symbolic"
        case .card: "auth-smartcard-symbolic"
        case .network: "network-offline-symbolic"
        case .problem: "dialog-warning-symbolic"
        }
    }
}
