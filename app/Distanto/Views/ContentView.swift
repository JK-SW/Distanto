import DistantoKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        Group {
            if model.profiles.isEmpty {
                WelcomeView()
            } else {
                ConnectView()
            }
        }
        .renameNotice(whenFree: !model.isMainWindowInUse)
        .sheet(item: $model.editing) { editor in
            ProfileEditorView(editor: editor)
        }
        .fileImporter(isPresented: $model.isImportingRDP, allowedContentTypes: [.rdpFile, .data]) { result in
            if case .success(let url) = result {
                // The file chosen in the dialog is readable by the sandboxed app while it is accessed.
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                model.importRDP(from: url)
            }
        }
        .confirmationDialog(
            Text(shared: model.askingToDelete.map(ProfileEditor.deleteQuestion) ?? ""),
            isPresented: Binding(
                get: { model.askingToDelete != nil }, set: { if !$0 { model.askingToDelete = nil } }),
            presenting: model.askingToDelete
        ) { profile in
            // Not `confirmDeletion`: the dialog may have cleared the question already.
            Button(role: .destructive) {
                model.delete(profile)
            } label: {
                Text(shared: ProfileEditor.Action.confirmDelete.title)
            }
        }
        .alert(item: $model.alert) { alert in
            Alert(title: Text(shared: alert.title), message: Text(shared: alert.message))
        }
        .onAppear {
            model.openLogWindow = { openWindow(id: WindowID.log) }
            model.openMainWindow = { openWindow(id: WindowID.main) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshMiddleware()
            model.windowActivated()
        }
    }
}

extension UTType {
    /// Remote Desktop connection file saved by the Microsoft client.
    static let rdpFile = UTType(filenameExtension: "rdp") ?? .data
}
