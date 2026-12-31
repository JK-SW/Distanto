import DistantoKit
import SwiftUI

/// Main window: the connections in the sidebar, the selected one with the card, status and Connect.
struct ConnectView: View {
    /// The sidebar can be hidden (e.g. with one connection); a button in the toolbar shows it again.
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            ConnectionSidebar()
                // Both: SwiftUI on macOS ignores the column width alone.
                .frame(minWidth: ConnectionSidebar.minimumWidth)
                .navigationSplitViewColumnWidth(
                    min: ConnectionSidebar.minimumWidth, ideal: ConnectionSidebar.minimumWidth,
                    max: ConnectionSidebar.maximumWidth
                )
                .toolbar(removing: .sidebarToggle)
        } detail: {
            ConnectionDetail()
                // Dragging the sidebar wider must not squeeze the overview and the notices.
                .frame(minWidth: ConnectionDetailWidth.minimum)
                .navigationSplitViewColumnWidth(
                    min: ConnectionDetailWidth.minimum, ideal: ConnectionDetailWidth.minimum
                )
                .toolbar {
                    if columns == .detailOnly {
                        ToolbarItem(placement: .navigation) {
                            Button {
                                withAnimation { columns = .all }
                            } label: {
                                Label(shared: AppCommand.showConnections.title, systemImage: "sidebar.left")
                            }
                            .help(Text(shared: AppCommand.showConnections.title))
                            .accessibilityIdentifier("toolbar.showSidebar")
                        }
                    }
                    AppToolbar()
                }
        }
        // The name of the connection is shown in the detail.
        .toolbar(removing: .title)
    }
}

/// The room the selected connection's details need: the overview and the notices with margins.
enum ConnectionDetailWidth {
    /// The overview, the notices and Connect.
    static let content: CGFloat = 440
    static let margin: CGFloat = 32
    static let minimum = content + 2 * margin
}

/// The windows a user looks for in the main window (also in the menus).
struct AppToolbar: ToolbarContent {
    @Environment(\.openWindow) private var openWindow

    var body: some ToolbarContent {
        // Keeps the buttons on the right.
        if #available(macOS 26, *) {
            ToolbarSpacer(.flexible)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                openWindow(id: WindowID.log)
            } label: {
                Label(shared: LogWindow.title, systemImage: "doc.text.magnifyingglass")
            }
            .help(Text(shared: LogWindow.title))
            .accessibilityIdentifier("toolbar.log")

            Button {
                openWindow(id: WindowID.shortcuts)
            } label: {
                Label(shared: AppCommand.keyboardShortcuts.title, systemImage: "keyboard")
            }
            .help(Text(shared: AppCommand.keyboardShortcuts.title))
            .accessibilityIdentifier("toolbar.shortcuts")
        }
    }
}

/// The selected connection: where it goes, whether everything is ready, the progress and Connect,
/// together in the middle of the window.
private struct ConnectionDetail: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let profile = model.selectedProfile, let shown = model.connectionDetail {
            FillingScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    content(profile, shown: shown)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, ConnectionDetailWidth.margin)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
        }
    }

    /// What `ConnectionDetailContent` (DistantoKit) says the page shows.
    private func content(_ profile: ConnectionProfile, shown: ConnectionDetailContent) -> some View {
        VStack(spacing: 14) {
            header(profile)
            if shown.showsOverview {
                ConnectionOverview(profile: profile, readiness: model.cardReadiness)
            }
            VStack(spacing: 10) {
                if shown.missingGateway {
                    MissingGatewayView(profile: profile)
                }
                if let status = shown.session {
                    SessionStatusView(status: status)
                }
                if shown.cardInUse {
                    InformationNotice(notice: .cardInUse)
                }
                if let other = shown.sameComputer {
                    InformationNotice(notice: .sameComputer(other))
                }
                if shown.gatewayUnreachable {
                    let notice = ConnectionNotice.gatewayUnreachable
                    NoticeView(
                        tone: notice.tone, systemImage: "wifi.exclamationmark", title: Text(shared: notice.title))
                }
                if let card = shown.card {
                    CardNoticeView(readiness: card)
                }
            }
            .animation(.default, value: model.signInCertificate)
            if shown.donationOffer {
                DonationOfferView()
                    .transition(.opacity)
            }
            VStack(spacing: 10) {
                if model.selectedDesktop != nil {
                    ShowDesktopButton()
                }
                ConnectButton()
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: ConnectionDetailWidth.content)
    }

    private func header(_ profile: ConnectionProfile) -> some View {
        HStack(spacing: 16) {
            AppIllustration(width: 76)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.title.weight(.bold))
                    .accessibilityIdentifier("detail.name")
                Text(profile.computer.description)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("detail.computer")
            }
            .lineLimit(2)
        }
        // Centered like the overview card and the button below it.
        .frame(maxWidth: .infinity)
    }
}

/// The remote desktop of the connection (or of the one to the same computer) comes forward.
private struct ShowDesktopButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.openSelectedDesktop()
        } label: {
            Text(shared: WindowCommand.showDesktop).frame(minWidth: 220)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.extraLarge)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("showDesktop")
    }
}

private struct ConnectButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let button = model.sessionButton
        if button != .connect {
            // Until the desktop is shown there is nothing to disconnect: the attempt is cancelled.
            Button(role: .destructive) {
                model.stopSelected()
            } label: {
                Text(shared: button.title).frame(minWidth: 220)
            }
            .controlSize(.extraLarge)
            .disabled(model.session.isStopping)
            .accessibilityIdentifier("disconnect")
        } else {
            Button {
                model.connect()
            } label: {
                Group {
                    if model.isPreparingConnection {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(shared: SessionButton.connect.title)
                    }
                }
                .frame(minWidth: 220)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.extraLarge)
            // Show Desktop has it with the desktop of a connection to the same computer.
            .keyboardShortcut(model.selectedDesktop == nil ? .defaultAction : nil)
            .disabled(!model.isReadyToConnect)
            .accessibilityIdentifier("connect")
        }
    }
}

private struct InformationNotice: View {
    let notice: ConnectionNotice

    var body: some View {
        NoticeView(
            tone: notice.tone, systemImage: "info.circle.fill", title: Text(shared: notice.title),
            message: notice.message.map { Text(shared: $0) })
    }
}

/// A connection saved by an older version without a gateway: Distanto connects only through one.
private struct MissingGatewayView: View {
    @Environment(AppModel.self) private var model
    let profile: ConnectionProfile

    var body: some View {
        let notice = ConnectionNotice.missingGateway
        NoticeView(
            tone: notice.tone, systemImage: "exclamationmark.shield.fill", title: Text(shared: notice.title),
            message: notice.message.map { Text(shared: $0) }
        ) {
            Button(shared: ConnectionCommand.editConnection.title) { model.beginEditing(profile) }
                .disabled(model.isBusy)
                .padding(.top, 4)
                .accessibilityIdentifier("missingGateway.edit")
        }
        .accessibilityIdentifier("missingGateway")
    }
}

/// Human readable connection progress and errors with advice.
struct SessionStatusView: View {
    let status: SessionStatus

    var body: some View {
        switch status {
        case .waiting(let connection):
            NoticeView(
                tone: status.tone, systemImage: nil,
                title: Text(shared: SessionStatus.waitingTitle),
                message: Text(shared: SessionStatus.waitingDetail(for: connection)), inProgress: true)
        case .stopping(let hadDesktop):
            NoticeView(
                tone: status.tone, systemImage: nil,
                title: Text(shared: SessionStatus.stoppingTitle(hadDesktop: hadDesktop)), inProgress: true)
        case .reconnecting:
            NoticeView(
                tone: status.tone, systemImage: nil, title: Text(shared: SessionStatus.reconnectingTitle),
                inProgress: true)
        case .steps(let current):
            ConnectionStepsView(current: current)
        case .connected:
            Label {
                Text(shared: SessionStatus.connectedTitle)
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            .font(.title3.weight(.semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(status.tone.background, in: Capsule())
        case .failed(let failure):
            FailureView(failure: failure)
        }
    }
}

/// One-time, unobtrusive offer to support the author (see `DonationPrompt`).
private struct DonationOfferView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // The heart is centered next to the message; the close button sits in the corner.
        HStack(spacing: 12) {
            Image(systemName: "heart.fill")
                .font(.title)
                .foregroundStyle(.pink)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(shared: DonationOffer.message)
                    .fixedSize(horizontal: false, vertical: true)
                Button(shared: DonationOffer.support) { model.finishDonationOffer(openingPage: true) }
                    .buttonStyle(.link)
            }
        }
        .padding(.trailing, 22)
        .font(.callout)
        .padding(12)
        .frame(maxWidth: 380)
        .overlay(alignment: .topTrailing) {
            Button {
                model.finishDonationOffer(openingPage: false)
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help(Text(shared: DonationOffer.close))
            .accessibilityLabel(Text(shared: DonationOffer.close))
            .padding(12)
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}
