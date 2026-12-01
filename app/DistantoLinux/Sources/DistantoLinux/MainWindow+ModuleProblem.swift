internal import CAdw
import DistantoKit
import Foundation

// The card module of the connection cannot be used as it is: missing, or waiting for approval
// (as the macOS app's ModuleProblemView).

extension MainWindow {
    func moduleNotice(_ problem: ModuleProblem) -> Widget? {
        let tone = CardReadiness.moduleProblem(problem).tone
        var lines = [
            label(problem.title.translated(), "heading", wraps: true),
            label(problem.message.translated(), "dim-label", wraps: true),
        ]
        let path: String
        switch problem {
        case .configuredMissing(let found), .invalidSignature(let found), .unreadable(let found),
            .needsApproval(let found, _):
            path = found
        }
        let file = label(path, "caption", "monospace", "dim-label", wraps: true)
        gtk_label_set_selectable(cast(file), 1)
        lines.append(file)
        if case .needsApproval(let path, let sha256) = problem {
            let approve = gtk_button_new_with_label(ModuleProblem.Approval.action.translated())
            gtk_widget_set_halign(approve, GTK_ALIGN_START)
            let reason = problem.approvalReason ?? .unknownSoftware
            on(approve, "clicked") { [weak self] in self?.confirmModule(path: path, sha256: sha256, reason: reason) }
            noticeButtons.append(approve)
            lines.append(approve)
        } else if let profile = model.selectedProfile, !(profile.pkcs11Module ?? "").isEmpty {
            // The module comes from the connection's settings (not found automatically).
            lines.append(editButton(profile))
        }
        return notice(icon: problem.isApproval ? "security-medium-symbolic" : "dialog-warning-symbolic", tone, lines)
    }

    private func editButton(_ profile: ConnectionProfile) -> Widget? {
        let edit = gtk_button_new_with_label(ConnectionCommand.editConnection.title.translated())
        gtk_widget_set_halign(edit, GTK_ALIGN_START)
        on(edit, "clicked") { [weak self] in self?.model.beginEditing(profile) }
        noticeButtons.append(edit)
        return edit
    }

    /// The module gets the PIN: approved only after the question, for exactly this file.
    private func confirmModule(path: String, sha256: String, reason: ModuleProblem.ApprovalReason) {
        let question = adw_alert_dialog_new(
            ModuleProblem.Approval.question(reason).translated(),
            ModuleProblem.Approval.message(path: path, reason: reason).translated())
        adw_alert_dialog_add_response(cast(question), "cancel", ModuleProblem.Approval.cancel.translated())
        adw_alert_dialog_add_response(cast(question), "use", ModuleProblem.Approval.confirm.translated())
        adw_alert_dialog_set_response_appearance(cast(question), "use", ADW_RESPONSE_DESTRUCTIVE)
        adw_alert_dialog_set_default_response(cast(question), "cancel")
        adw_alert_dialog_set_close_response(cast(question), "cancel")
        on(
            question, "response",
            with: { [weak self] response in
                guard let self, let response, String(cString: response.assumingMemoryBound(to: CChar.self)) == "use"
                else { return }
                model.approveModule(path: path, sha256: sha256)
            })
        adw_dialog_present(cast(question), window)
    }
}

extension ModuleProblem {
    fileprivate var isApproval: Bool {
        if case .needsApproval = self { return true }
        return false
    }
}
