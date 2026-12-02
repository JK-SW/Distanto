internal import CAdw
import DistantoKit

// The main window's alerts.

extension MainWindow {
    /// One alert at a time; closing it clears only that alert, then shows the next one, if any.
    func showAlert() {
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
}
