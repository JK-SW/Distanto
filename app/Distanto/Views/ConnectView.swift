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
        if let profile = model.selectedProfile {
            let readiness = model.cardReadiness
            FillingScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    content(profile, readiness: readiness)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, ConnectionDetailWidth.margin)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
        }
    }

    private func content(_ profile: ConnectionProfile, readiness: CardReadiness) -> some View {
        let running = model.session.isRunning
        // While connecting, the steps take the place of the overview.
        let connecting = model.session.phase?.connectionStep != nil
        return VStack(spacing: 14) {
            header(profile)
            if !connecting {
                ConnectionOverview(profile: profile, readiness: readiness)
            }
            VStack(spacing: 10) {
                if profile.gateway == nil {
                    MissingGatewayView(profile: profile)
                }
                SessionStatusView(phase: model.session.phase, stopping: model.session.isStopping)
                if !running {
                    GatewayStatusView()
                    CardNoticeView(readiness: readiness)
                }
            }
            .animation(.default, value: model.signInCertificate)
            if model.showsDonationOffer && !running {
                DonationOfferView()
                    .transition(.opacity)
            }
            ConnectButton()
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

private struct ConnectButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let button = SessionButton(phase: model.session.phase, running: model.session.isRunning)
        if button != .connect {
            // Until the desktop is shown there is nothing to disconnect: the attempt is cancelled.
            Button(role: .destructive) {
                model.session.stop()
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
            .keyboardShortcut(.defaultAction)
            .disabled(!model.isReadyToConnect)
            .accessibilityIdentifier("connect")
        }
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

/// A problem with the gateway found while idle (the chip shows when it is fine).
private struct GatewayStatusView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Not next to a failure that already says the gateway is unreachable; after an interrupted
        // connection it shows whether the network is back.
        if model.shownGatewayStatus == .unreachable {
            let notice = ConnectionNotice.gatewayUnreachable
            NoticeView(tone: notice.tone, systemImage: "wifi.exclamationmark", title: Text(shared: notice.title))
        }
    }
}

/// Human readable connection progress and errors with advice.
struct SessionStatusView: View {
    let phase: SessionPhase?
    /// Cancel or Disconnect was chosen and the client is quitting.
    var stopping = false

    var body: some View {
        if let status = SessionStatus(phase: phase, stopping: stopping) {
            switch status {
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
