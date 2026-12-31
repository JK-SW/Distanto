import DistantoKit
import SwiftUI

/// A failed connection: the shared title, advice and action (DistantoKit), drawn the macOS way.
struct FailureView: View {
    @Environment(AppModel.self) private var model
    let failure: SessionFailure

    var body: some View {
        let context = model.failureContext
        NoticeView(
            tone: failure.tone, systemImage: failure.symbol.systemImage, title: Text(shared: failure.title),
            message: Text(shared: failure.advice(context))
        ) {
            if let action = failure.action(context) {
                Button {
                    perform(action)
                } label: {
                    Text(shared: action.title)
                }
                .disabled(!model.canConnectAgain)
                .padding(.top, 4)
                .accessibilityIdentifier(action.accessibilityIdentifier)
            }
        }
        .accessibilityIdentifier("failure")
    }

    private func perform(_ action: FailureAction) {
        switch action {
        case .trustNewComputerCertificate: model.trustNewComputerCertificate()
        case .connectWithWeakerSecurity: model.connectWithWeakerSecurity()
        case .tryNLAAgain: model.tryNLAAgain()
        }
    }
}

extension FailureAction {
    var accessibilityIdentifier: String {
        switch self {
        case .trustNewComputerCertificate: "failure.trustCertificate"
        case .connectWithWeakerSecurity: "failure.weakerSecurity"
        case .tryNLAAgain: "failure.tryNLA"
        }
    }
}

extension FailureSymbol {
    var systemImage: String {
        switch self {
        case .untrusted: "xmark.shield.fill"
        case .weakerSecurity: "exclamationmark.shield.fill"
        case .account: "person.crop.circle.badge.xmark"
        case .time: "clock.badge.exclamationmark"
        case .card: "creditcard.trianglebadge.exclamationmark"
        case .network: "wifi.exclamationmark"
        case .problem: "exclamationmark.triangle.fill"
        }
    }
}
