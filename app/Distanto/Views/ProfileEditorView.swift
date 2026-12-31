import DistantoKit
import SwiftUI

/// Sheet for creating or editing a connection.
struct ProfileEditorView: View {
    @Environment(AppModel.self) private var model
    @Bindable var editor: ProfileEditor
    @State private var confirmDelete = false
    /// Displays connected now (updated when they change), for the full screen display.
    @State private var displays: [ConnectedDisplay] = []
    /// Open when the connection already uses an advanced setting; only the user closes it.
    @State private var showAdvanced: Bool

    init(editor: ProfileEditor) {
        self.editor = editor
        _showAdvanced = State(initialValue: editor.usesAdvancedSettings)
    }

    /// A whole row that opens and closes the advanced settings, like the rows of System Settings.
    private var advancedToggle: some View {
        Button {
            withAnimation { showAdvanced.toggle() }
        } label: {
            HStack {
                Text(shared: ProfileEditor.Section.advanced.title)
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(showAdvanced ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("profile.advanced")
        .accessibilityValue(Text(shared: ProfileEditor.Section.openState(showAdvanced)))
    }

    /// Settings most connections never change.
    @ViewBuilder private var advancedSettings: some View {
        Picker(selection: $editor.certificateSHA1) {
            Text(shared: ProfileEditor.automaticCertificate).tag(String?.none)
            ForEach(certificateChoices) { certificate in
                Text(shared: ProfileEditor.certificate(certificate, locale: .app)).tag(Optional(certificate.sha1))
            }
            if editor.chosenCertificateIsMissing(from: certificateChoices) {
                Text(shared: ProfileEditor.certificateNotOnCard).tag(editor.certificateSHA1)
            }
        } label: {
            title(.certificate)
        }
        .help(for: .certificate)

        let remembered = model.rememberedSecurity(for: editor.id)
        Picker(selection: $editor.security) {
            ForEach(ConnectionSecurity.allCases, id: \.self) { security in
                Text(shared: security.title(remembered: remembered)).tag(security)
            }
        } label: {
            title(.security)
        }
        .help(Text(verbatim: editor.securityHelp.map { $0.translated() }.joined(separator: " ")))
        .accessibilityIdentifier("profile.security")

        Picker(selection: $editor.windowsSignIn) {
            ForEach(WindowsSignIn.allCases, id: \.self) { signIn in
                Text(shared: signIn.title).tag(signIn)
            }
        } label: {
            title(.windowsSignIn)
        }
        .help(for: .windowsSignIn)
        .accessibilityIdentifier("profile.windowsSignIn")
        if let signInNote = editor.windowsSignInNote {
            note(signInNote)
        }

        if editor.keepSessionActiveAvailable {
            Toggle(isOn: $editor.keepSessionActive) { title(.keepSessionActive) }
                .accessibilityIdentifier("profile.keepSessionActive")
            note(ProfileEditor.keepSessionActiveNote)
        }

        TextField(text: $editor.pkcs11Module, prompt: placeholder(.module)) { title(.module) }
            .help(for: .module)
            .accessibilityIdentifier("profile.module")
        message(editor.moduleMessage)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if editor.isImported {
                    Section {
                        Label {
                            Text(shared: ProfileEditor.importWarning)
                        } icon: {
                            Image(systemName: "exclamationmark.shield.fill")
                        }
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("profile.importWarning")
                    } header: {
                        Text(shared: ProfileEditor.Section.importedConnection.title)
                    }
                }
                Section {
                    TextField(text: $editor.name) { title(.name) }
                        .accessibilityIdentifier("profile.name")
                    TextField(text: $editor.computer, prompt: placeholder(.computer)) { title(.computer) }
                        .textContentType(.URL)
                        .accessibilityIdentifier("profile.computer")
                    message(editor.computerMessage)
                    TextField(text: $editor.gateway, prompt: placeholder(.gateway)) { title(.gateway) }
                        .textContentType(.URL)
                        .accessibilityIdentifier("profile.gateway")
                    message(editor.gatewayMessage)
                } header: {
                    Text(shared: ProfileEditor.Section.connection.title)
                } footer: {
                    footer(.connection)
                }

                Section {
                    Picker(selection: $editor.displayMode) {
                        ForEach(DisplaySettings.Mode.allCases, id: \.self) { mode in
                            Text(shared: mode.title).tag(mode)
                        }
                    } label: {
                        title(.showAs)
                    }
                    .accessibilityIdentifier("profile.displayMode")
                    if editor.showsWindowSize {
                        Picker(selection: $editor.windowSize) {
                            Text(shared: ProfileEditor.automaticWindowSize(locale: .app)).tag(WindowSize?.none)
                            ForEach(sizes, id: \.self) { size in
                                Text(size.description).tag(Optional(size))
                            }
                        } label: {
                            title(.windowSize)
                        }
                        .accessibilityIdentifier("profile.windowSize")
                    }
                    if editor.showsFullScreenDisplay(connectedDisplays: displays.count) {
                        Picker(selection: $editor.fullScreenDisplay) {
                            Text(shared: ProfileEditor.mainDisplay).tag(DisplayChoice?.none)
                            ForEach(displayOptions, id: \.self) { option in
                                Text(shared: ProfileEditor.display(option)).tag(Optional(option.choice))
                            }
                        } label: {
                            title(.fullScreenDisplay)
                        }
                        .help(for: .fullScreenDisplay)
                        .accessibilityIdentifier("profile.fullScreenDisplay")
                    }
                    Picker(selection: $editor.scale) {
                        Text(shared: ProfileEditor.automatic).tag(Int?.none)
                        ForEach(editor.scales, id: \.self) { scale in
                            Text(ProfileEditor.percent(scale, locale: .app)).tag(Optional(scale))
                        }
                    } label: {
                        title(.scale)
                    }
                    .help(for: .scale)
                    .accessibilityIdentifier("profile.scale")
                } header: {
                    Text(shared: ProfileEditor.Section.display.title)
                }

                Section {
                    Toggle(isOn: $editor.clipboard) { title(.clipboard) }
                        .accessibilityIdentifier("profile.clipboard")
                    Toggle(isOn: $editor.audio) { title(.audio) }
                        .accessibilityIdentifier("profile.audio")
                    Toggle(isOn: $editor.scrollLikeThisMac) { title(.scrollDirection) }
                } header: {
                    Text(shared: ProfileEditor.Section.sharingAndInput.title)
                }

                Section {
                    advancedToggle
                    if showAdvanced {
                        advancedSettings
                    } else {
                        // Saving is blocked by a setting the closed section hides.
                        message(editor.moduleMessage)
                    }
                } footer: {
                    footer(.advanced)
                }
            }
            .formStyle(.grouped)

            Divider()
            if let text = editor.sameConnectionMessage {
                Label(shared: text, systemImage: "info.circle")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.horizontal, .top])
                    .accessibilityIdentifier("profile.sameConnection")
            }
            HStack {
                if !editor.isNew {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Text(shared: ProfileEditor.Action.delete.title)
                    }
                    Button(shared: ProfileEditor.Action.duplicate.title) { model.duplicateEdited() }
                        .disabled(!editor.canDuplicate)
                        .help(Text(shared: editor.duplicateHelp ?? ""))
                        .accessibilityIdentifier("profile.duplicate")
                }
                Spacer()
                Button(role: .cancel) {
                    model.editing = nil
                } label: {
                    Text(shared: ProfileEditor.Action.cancel.title)
                }
                .keyboardShortcut(.cancelAction)
                Button(shared: ProfileEditor.Action.save.title) {
                    if let profile = editor.makeProfile() { model.save(profile) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!editor.canSave)
            }
            .padding()
        }
        .frame(width: 480)
        .onAppear { displays = ConnectedDisplay.current }
        .onReceive(Self.displaysChanged) { _ in displays = ConnectedDisplay.current }
        // Within the main window's smallest size (the form scrolls).
        .frame(height: 420)
        .confirmationDialog(
            Text(shared: savedProfile.map(ProfileEditor.deleteQuestion) ?? ""), isPresented: $confirmDelete
        ) {
            Button(role: .destructive) {
                if let savedProfile { model.delete(savedProfile) }
            } label: {
                Text(shared: ProfileEditor.Action.confirmDelete.title)
            }
        }
    }

    private var savedProfile: ConnectionProfile? { model.profiles.first { $0.id == editor.id } }

    private func title(_ field: ProfileEditor.Field) -> Text { Text(shared: field.title) }

    private func placeholder(_ field: ProfileEditor.Field) -> Text? { field.placeholder.map { Text(shared: $0) } }

    private func footer(_ section: ProfileEditor.Section) -> some View {
        Text(shared: section.footer ?? "").foregroundStyle(.secondary)
    }

    private func note(_ text: LocalizedText) -> some View {
        Text(shared: text).foregroundStyle(.secondary).font(.callout)
    }

    /// Advice for an empty field in gray, an error that blocks saving in red.
    @ViewBuilder private func message(_ message: ProfileEditor.Message?) -> some View {
        if let message {
            Text(shared: message.text).foregroundStyle(message.isError ? .red : .secondary).font(.callout)
        }
    }

    /// Valid sign-in certificates of the inserted card.
    private var certificateChoices: [CardCertificate] {
        ProfileEditor.certificates(on: model.cards.certificates, at: Date())
    }

    /// Presets that fit on this display, plus the current size if it is a custom one.
    private var sizes: [WindowSize] {
        let screen = ScreenMetrics.current
        return editor.windowSizes { screen?.fits($0) ?? true }
    }

    private var displayOptions: [ConnectedDisplay.Option] {
        ConnectedDisplay.options(chosen: editor.fullScreenDisplay, among: displays)
    }

    private static let displaysChanged = NotificationCenter.default.publisher(
        for: NSApplication.didChangeScreenParametersNotification)
}

extension View {
    /// The field's explanation as a tooltip; nothing for a field without one (security has its own).
    @ViewBuilder fileprivate func help(for field: ProfileEditor.Field) -> some View {
        if let help = field.help {
            self.help(Text(shared: help))
        } else {
            self
        }
    }
}
