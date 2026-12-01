import DistantoKit
import SwiftUI

/// The card module of the connection cannot be used as it is: missing, or waiting for approval.
struct ModuleProblemView: View {
    @Environment(AppModel.self) private var model
    let problem: ModuleProblem
    @State private var confirming = false
    private var reason: ModuleProblem.ApprovalReason { problem.approvalReason ?? .unverifiedPublisher }

    var body: some View {
        NoticeView(
            tone: tone, systemImage: systemImage, title: Text(shared: problem.title),
            message: Text(shared: problem.message)
        ) {
            switch problem {
            case .configuredMissing(let path):
                pathText(path)
                editButton
            case .invalidSignature(let path), .unreadable(let path):
                pathText(path)
                if isConfigured { editButton }
            case .needsApproval(let path, let sha256):
                pathText(path)
                Button(shared: ModuleProblem.Approval.action) { confirming = true }
                    .disabled(model.isBusy)
                    .padding(.top, 4)
                    .accessibilityIdentifier("module.approve")
                    .alert(Text(shared: ModuleProblem.Approval.question(reason)), isPresented: $confirming) {
                        Button(role: .destructive) {
                            model.approveModule(path: path, sha256: sha256)
                        } label: {
                            Text(shared: ModuleProblem.Approval.confirm)
                        }
                        Button(role: .cancel) {
                        } label: {
                            Text(shared: ModuleProblem.Approval.cancel)
                        }
                    } message: {
                        Text(shared: ModuleProblem.Approval.message(path: path, reason: reason))
                    }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("moduleProblem")
    }

    private var tone: StatusTone { CardReadiness.moduleProblem(problem).tone }

    private var systemImage: String {
        switch problem {
        case .configuredMissing: "exclamationmark.triangle.fill"
        case .needsApproval: "exclamationmark.shield.fill"
        case .invalidSignature, .unreadable: "xmark.shield.fill"
        }
    }

    private func pathText(_ path: String) -> some View {
        Text(verbatim: (path as NSString).abbreviatingWithTildeInPath)
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
    }

    /// The module comes from the connection's settings (not found automatically).
    private var isConfigured: Bool {
        !(model.selectedProfile?.pkcs11Module ?? "").isEmpty
    }

    @ViewBuilder private var editButton: some View {
        if let profile = model.selectedProfile {
            Button(shared: ConnectionCommand.editConnection.title) { model.beginEditing(profile) }
                .disabled(model.isBusy)
                .padding(.top, 4)
        }
    }
}
