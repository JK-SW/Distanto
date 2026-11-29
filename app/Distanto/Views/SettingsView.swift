import DistantoKit
import SwiftUI

/// Distanto → Settings: options of the app itself (each connection has its own settings).
struct SettingsView: View {
    @Bindable var updater: Updater

    var body: some View {
        Form {
            Section {
                ForEach(AppSettings.connectionOptions, id: \.self) { option in
                    if let key = option.defaultsKey {
                        StoredOptionToggle(option: option, key: key)
                    }
                }
            } header: {
                Text(shared: AppSettings.connectionSection)
            } footer: {
                Text(shared: AppSettings.connectionFooter)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle(isOn: $updater.automaticallyChecksForUpdates) {
                    OptionLabel(option: .automaticUpdates, updatesAvailable: updater.isAvailable)
                }
                .disabled(!updater.isAvailable)
                .accessibilityIdentifier("settings.automaticUpdates")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A switch stored in the user defaults under the option's key (`AppSettings.Option.defaultsKey`).
private struct StoredOptionToggle: View {
    let option: AppSettings.Option
    @AppStorage private var isOn: Bool

    init(option: AppSettings.Option, key: String) {
        self.option = option
        _isOn = AppStorage(wrappedValue: SessionOptions.onByDefault, key)
    }

    var body: some View {
        Toggle(isOn: $isOn) { OptionLabel(option: option) }
            .accessibilityIdentifier(identifier)
    }

    private var identifier: String {
        switch option {
        case .keepConnection: "settings.keepConnection"
        case .preventSleep: "settings.preventSleep"
        case .confirmDisconnect: "settings.confirmDisconnect"
        case .automaticUpdates: "settings.automaticUpdates"
        }
    }
}

private struct OptionLabel: View {
    let option: AppSettings.Option
    var updatesAvailable = true

    var body: some View {
        Text(shared: option.title)
        Text(shared: option.explanation(updatesAvailable: updatesAvailable))
    }
}
