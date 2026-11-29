import DistantoKit
import SwiftUI

extension CardReadiness {
    private var systemImage: String {
        switch self {
        case .ready, .expired: "calendar.badge.exclamationmark"
        case .noCard: "creditcard"
        default: "exclamationmark.triangle.fill"
        }
    }

    @MainActor fileprivate var notice: NoticeView<EmptyView> {
        NoticeView(
            tone: tone, systemImage: systemImage, title: Text(shared: title), message: advice.map { Text(shared: $0) })
    }
}

/// The link to the card software a user most likely needs.
struct MiddlewareDownloadLink: View {
    var body: some View {
        if let url = PKCS11ModuleLocator.knownMiddleware.first?.downloadURL {
            Link(destination: url) { Text(shared: CardReadiness.downloadMiddleware) }
                .font(.callout.weight(.semibold))
        }
    }
}

/// What to do about the card.
struct CardNoticeView: View {
    let readiness: CardReadiness

    var body: some View {
        switch readiness {
        case .moduleProblem(let problem):
            ModuleProblemView(problem: problem)
        case .noMiddleware:
            NoticeView(
                tone: readiness.tone, systemImage: "exclamationmark.triangle.fill", title: Text(shared: readiness.title)
            ) {
                MiddlewareDownloadLink()
            }
        default:
            if readiness.needsNotice {
                readiness.notice
            }
        }
    }
}

/// The card at the bottom of the sidebar: whose it is and whether it can be used.
struct CardStatusTile: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let readiness = model.cardReadiness
        HStack(spacing: 10) {
            Image(systemName: "creditcard.fill")
                .font(.title3)
                .foregroundStyle(
                    readiness.tone == .neutral ? AnyShapeStyle(.tertiary) : AnyShapeStyle(readiness.tone.color)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                if case .ready(let certificate, _, _) = readiness {
                    Text(certificate.holderName)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                } else {
                    Text(shared: CardReadiness.tileTitle)
                        .font(.callout.weight(.semibold))
                }
                Text(shared: readiness.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            badge(readiness)
        }
        .padding(10)
        .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cardStatus")
    }

    @ViewBuilder private func badge(_ readiness: CardReadiness) -> some View {
        if model.isCardActive {
            CardCheckIndicator()
        } else if let symbol = readiness.tone.symbol {
            Image(systemName: "\(symbol).circle.fill").foregroundStyle(readiness.tone.color)
        }
    }
}

/// A spinner while the card is read or checked.
struct CardCheckIndicator: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isCardActive {
            ProgressView().controlSize(.small)
                .help(
                    model.cards.isChecking
                        ? Text(shared: CardReadiness.checking) : Text(shared: CardReadiness.reading.summary))
        }
    }
}
