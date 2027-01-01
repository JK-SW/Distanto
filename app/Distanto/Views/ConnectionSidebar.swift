import DistantoKit
import SwiftUI

/// The saved connections, the card and the commands to add a connection.
struct ConnectionSidebar: View {
    @Environment(AppModel.self) private var model

    /// Opens at the minimum width: a long name or address is shortened, the user can widen the
    /// sidebar up to the maximum.
    static let minimumWidth: CGFloat = 230
    static let maximumWidth: CGFloat = 380

    var body: some View {
        List(selection: selection) {
            Section {
                ForEach(model.connections.rows) { row in
                    ConnectionRow(row: row)
                        .tag(row.id)
                }
            } header: {
                Text(shared: ConnectionList.title)
            }
        }
        // A double click (or Return) shows the connection's remote desktop, or connects.
        // A right click below the connections: without one.
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let id = ids.first {
                connectionMenu(id)
            } else {
                Button(shared: ConnectionCommand.newConnection.title) { model.beginNewProfile() }
                Button(shared: ConnectionCommand.importRDPFile.title) { model.isImportingRDP = true }
            }
        } primaryAction: { ids in
            if let id = ids.first { model.open(id) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                CardStatusTile()
                HStack {
                    Button {
                        model.beginNewProfile()
                    } label: {
                        Label {
                            Text(shared: ConnectionCommand.newConnection.title)
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                    .accessibilityIdentifier("sidebar.new")
                    Spacer()
                    Button {
                        model.isImportingRDP = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .help(Text(shared: ConnectionCommand.importRDPFile.title))
                    .accessibilityLabel(Text(shared: ConnectionCommand.importRDPFile.title))
                    .accessibilityIdentifier("sidebar.import")
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 6)
            }
            .padding(10)
        }
    }

    @ViewBuilder private func connectionMenu(_ id: UUID) -> some View {
        let sections = model.menu(of: id)
        ForEach(sections.indices, id: \.self) { index in
            if index > 0 { Divider() }
            ForEach(sections[index], id: \.command) { item in
                Button(role: item.command == .delete ? .destructive : nil) {
                    model.perform(item.command, on: id)
                } label: {
                    Text(shared: item.command.title)
                }
                .disabled(!item.isEnabled)
            }
        }
    }

    private var selection: Binding<UUID?> {
        Binding(get: { model.selectedProfile?.id }, set: { if let id = $0 { model.select(id) } })
    }
}

private struct ConnectionRow: View {
    @Environment(AppModel.self) private var model
    let row: ConnectionList.Row

    /// It runs: its settings must not change.
    private var isActive: Bool { model.isActive(row.profile) }

    var body: some View {
        let status = model.rowStatus(of: row.id)
        HStack(spacing: 6) {
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name)
                        .lineLimit(1)
                    Text(row.computer)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } icon: {
                Image(systemName: "desktopcomputer")
            }
            .labelStyle(CenteredIconLabelStyle())
            // The texts get the room first, not the spacer before the button.
            .layoutPriority(1)
            Spacer(minLength: 4)
            if let status {
                ConnectionRowStatusView(status: status)
            }
            // The status takes the place of the button, which a running connection does not offer.
            if !isActive {
                Button {
                    model.beginEditing(row.profile)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(.borderless)
                .help(Text(shared: ConnectionCommand.editConnection.title))
                .accessibilityLabel(Text(shared: ConnectionCommand.editConnection.title))
                .accessibilityIdentifier("connection.edit")
            }
        }
        .padding(.vertical, 3)
    }
}

/// How the connection is doing, as an icon: the row keeps its height. The words are in the tooltip
/// and for screen readers.
private struct ConnectionRowStatusView: View {
    /// Increased in the selected row of the active window: the icon turns white like the texts.
    @Environment(\.backgroundProminence) private var prominence
    let status: ConnectionRowStatus

    var body: some View {
        Group {
            if let symbol = status.mark.symbol {
                Image(systemName: symbol)
                    .foregroundStyle(
                        prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(status.tone.color))
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: 20, height: 16)
        .help(Text(shared: status.title))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(shared: status.title))
        .accessibilityIdentifier("connection.status")
    }
}

extension ConnectionRowStatus.Mark {
    /// `nil`: a spinner.
    fileprivate var symbol: String? {
        switch self {
        case .progress: nil
        case .clock: "clock"
        case .key: "key.fill"
        case .checkmark: "checkmark.circle.fill"
        case .arrows: "arrow.triangle.2.circlepath"
        case .warning: "exclamationmark.triangle.fill"
        }
    }
}

/// The icon centered on both lines of the row, level with the edit button (a plain label aligns
/// it with the first line).
private struct CenteredIconLabelStyle: LabelStyle {
    /// Increased in the selected row of the active window: the icon turns white like the texts.
    @Environment(\.backgroundProminence) private var prominence

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 8) {
            configuration.icon
                // The accent color of the sidebar's own labels.
                .foregroundStyle(prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
                .frame(width: 20)
            configuration.title
        }
    }
}
