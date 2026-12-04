import DistantoKit
import SwiftUI

/// The selected connection at a glance: the card, the gateway and the sign-in certificate, each
/// with its state.
struct ConnectionOverview: View {
    @Environment(AppModel.self) private var model
    let profile: ConnectionProfile
    let readiness: CardReadiness

    var body: some View {
        let summary = ConnectionSummary(profile: profile, readiness: readiness, gateway: model.shownGatewayStatus)
        VStack(spacing: 0) {
            ForEach(Array(summary.rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Divider() }
                OverviewRow(label: Text(shared: row.kind.label)) {
                    value(row)
                } status: {
                    // The row keeps the spinner's height when it goes (else the overview moves), without a
                    // gap before the mark.
                    ZStack(alignment: .trailing) {
                        if row.kind == .card { ProgressView().controlSize(.small).hidden().frame(width: 0) }
                        HStack(spacing: 8) {
                            // A check of a ready card runs next to its state: Connect stays possible meanwhile.
                            if row.kind == .card { CardCheckIndicator() }
                            if let mark = row.mark {
                                OverviewStatus(
                                    tone: mark.tone, text: mark.word?.text.map { Text(shared: $0) }, dot: mark.hasDot,
                                    identifier: row.kind != .card
                                        ? "" : mark.word == .checking ? "overview.cardChecking" : "overview.cardReady")
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview")
    }

    @ViewBuilder private func value(_ row: ConnectionSummary.Row) -> some View {
        let text = Text(shared: row.value.text(locale: .app)).foregroundStyle(row.value.isState ? .secondary : .primary)
        if case .name = row.value, row.kind == .gateway {
            text.textSelection(.enabled)  // the address can be copied
        } else {
            text
        }
    }
}

private struct OverviewRow<Value: View, Status: View>: View {
    let label: Text
    @ViewBuilder var value: Value
    @ViewBuilder var status: Status

    var body: some View {
        HStack(spacing: 10) {
            label
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            value
                .fontWeight(.medium)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            status
        }
        .font(.callout)
        .padding(.vertical, 9)
    }
}

/// A colored dot (none next to a spinner), with a word when the value alone does not say it.
private struct OverviewStatus: View {
    let tone: StatusTone
    let text: Text?
    var dot = true
    var identifier = ""

    var body: some View {
        HStack(spacing: 6) {
            if dot {
                Circle()
                    .fill(tone.color)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
            }
            if let text {
                text
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tone.color)
                    .accessibilityIdentifier(identifier)
            }
        }
        .fixedSize()
    }
}
