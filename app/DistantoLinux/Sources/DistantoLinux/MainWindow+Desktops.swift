internal import CAdw
import DistantoKit
import Foundation

// The remote desktops' windows and this one bring each other forward (each needs what the window
// system gave the window the user clicked in).
//
// Closing the window quits Distanto. With connections open it asks first and ends them: a client left
// running without the app would have no status, log or PIN dialog guard.

extension MainWindow {
    func followDesktops(from window: Widget?) {
        model.onShowMainWindow = { [weak self] token in
            guard let self, let window = self.window else { return }
            if token.isEmpty {  // nothing the user clicked: a connection did not start
                comeForward(because: model.alert?.title ?? SessionFailure.other("").title)
            } else {
                distanto_present(cast(window), token)
            }
        }
        model.onOpenDesktop = { [weak self] id in
            guard let self else { return }
            // Without a token the client still restores its window and asks for the front.
            let token = distanto_activation_token(self.window)
            defer { g_free(token) }
            self.model.activateDesktop(id, token: token.map { String(cString: $0) } ?? "none")
        }
        model.onClientEnded = { [weak self] id, end in self?.clientEnded(id, end) }
        // The gateway and a card reported missing are checked again when the user comes back.
        on(
            window, "notify::is-active",
            with: { [weak self] _ in
                guard let self, let window = self.window, gtk_window_is_active(cast(window)) != 0 else { return }
                g_application_withdraw_notification(cast(gtk_window_get_application(cast(window))), Self.failureNotice)
                self.model.windowActivated()
            })
        onCloseRequest(window) { [weak self] in self?.staysOpen() ?? false }
    }

    /// The remote desktop of the connection (or of the one to the same computer) comes forward.
    func showDesktopButton() -> Widget? {
        let button = styled(
            gtk_button_new_with_label(WindowCommand.showDesktop.translated()), "pill", "suggested-action")
        gtk_widget_set_size_request(button, 280, 44)
        gtk_widget_set_halign(button, GTK_ALIGN_CENTER)
        on(button, "clicked") { [weak self] in self?.model.openSelectedDesktop() }
        return button
    }

    private var isRunning: Bool { model.sessions.contains { $0.controller.isRunning } }

    /// The user closes the window.
    func staysOpen() -> Bool {
        switch quit.decide(sessionRunning: isRunning) {
        case .quitNow: return false
        case .keepWaiting: return true
        case .ask:
            askToQuit()
            return true
        }
    }

    private func askToQuit() {
        guard !quitQuestionOpen else { return }
        quitQuestionOpen = true
        let dialog = adw_alert_dialog_new(
            QuitQuestion.title.translated(),
            QuitQuestion.message(connections: model.activeSessions.count).translated())
        adw_alert_dialog_add_response(cast(dialog), Response.cancel, QuitQuestion.cancel.translated())
        adw_alert_dialog_add_response(cast(dialog), Response.quit, QuitQuestion.quit.translated())
        adw_alert_dialog_set_response_appearance(cast(dialog), Response.quit, ADW_RESPONSE_DESTRUCTIVE)
        adw_alert_dialog_set_close_response(cast(dialog), Response.cancel)
        on(
            dialog, "response",
            with: { [weak self] response in
                guard let self else { return }
                quitQuestionOpen = false
                guard let response, String(cString: response.assumingMemoryBound(to: CChar.self)) == Response.quit
                else { return }
                disconnectAndQuit()
            })
        adw_dialog_present(cast(dialog), window)
    }

    private enum Response {
        static let cancel = "cancel"
        static let quit = "quit"
    }

    private func disconnectAndQuit() {
        let connected = model.sessions.contains(where: \.hasDesktop)
        quit.begin()
        model.stopAll()
        guard isRunning else { return finishQuit() }  // they ended meanwhile
        // A client is killed if it does not quit in time; the deadline is a last resort.
        Task { [weak self] in
            try? await Task.sleep(for: ClientStop.quitDeadline(connected: connected))
            self?.finishQuit()
        }
    }

    func clientEnded(_ id: UUID, _ end: SessionEnd) {
        if quit.isWaiting {
            if !isRunning { finishQuit() }
            return
        }
        // Its page says what happened; the user may wait for it in another remote desktop.
        guard case .failed(let failure) = end, let window, gtk_window_is_active(cast(window)) == 0,
            model.isBehindDesktop(id)
        else { return }
        model.select(id)
        comeForward(because: failure.title)
    }

    private static var failureNotice: String { "connection-failed" }

    /// The window comes forward to tell why the selected connection failed. The window system may
    /// refuse it (the user is in another window): then a notification says it, also over a full screen.
    private func comeForward(because reason: LocalizedText) {
        gtk_window_present(cast(window))
        let name = model.selectedProfile?.name ?? "Distanto"
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, let window, gtk_window_is_active(cast(window)) == 0 else { return }
            let notice = g_notification_new(name)
            defer { g_object_unref(UnsafeMutableRawPointer(notice)) }
            g_notification_set_body(notice, reason.translated())
            g_notification_set_priority(notice, G_NOTIFICATION_PRIORITY_URGENT)
            // A click activates the app: the window comes forward (`present(in:)`).
            g_application_send_notification(
                cast(gtk_window_get_application(cast(window))), Self.failureNotice, notice)
        }
    }

    private func finishQuit() {
        if quit.finish() { gtk_window_destroy(cast(window)) }
    }
}
