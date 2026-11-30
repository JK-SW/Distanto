internal import CAdw
import DistantoKit
import Foundation

// Save Log in the log window: a ZIP archive (`LogArchive`) where the user chooses.
extension ConnectionLogWindow {
    /// Asks where to save the archive (`LogArchive`: the important messages, the whole log and the
    /// diagnostic information, without the names of the computer, the gateway and the account).
    func chooseSaveFile() {
        let now = Date.now
        let dialog = gtk_file_dialog_new()
        gtk_file_dialog_set_initial_name(dialog, LogArchive.name(at: now))
        let request = Unmanaged.passRetained(SaveRequest(window: self, date: now)).toOpaque()
        gtk_file_dialog_save(dialog, cast(window), nil, chosenSaveFile, request)
        g_object_unref(UnsafeMutableRawPointer(dialog))  // the call keeps it until it answers
    }

    func saveLog(to target: URL, at date: Date) {
        let session = model.session
        let anonymizer = model.logAnonymizer
        let important = LogWindow.importantText(session.eventEntries) {
            $0.message(locale: Texts.locale)?.translated()
        }
        let (file, lines) = (session.logFileURL, session.log.texts)
        let folder = String(LogArchive.name(at: date).dropLast(".zip".count))
        let model = model
        Task { [weak self] in
            // The readers off the main thread: pcscd may be slow to answer (starting, or stuck).
            let readers = await Task.detached { AppModel.readerNames() }.value
            let diagnostics = model.linuxDiagnosticReport(at: date, readers: readers).text
            let log = await LogWindow.wholeLog(file: file, lines: lines)
            let result = await Task.detached {
                Result {
                    try LogArchive.save(
                        to: target, folder: folder,
                        .init(log: log, important: important, diagnostics: diagnostics), anonymizer: anonymizer)
                }
            }.value
            if case .failure(let error) = result { self?.showError(error) }
        }
    }

    private func showError(_ error: any Error) {
        let dialog = adw_alert_dialog_new(LogWindow.save.translated(), error.localizedDescription)
        adw_alert_dialog_add_response(cast(dialog), "ok", AppAlert.dismiss.translated())
        adw_dialog_present(cast(dialog), window)
    }
}

/// The window that asked where to save the log, until the file dialog answers.
private final class SaveRequest {
    weak var window: ConnectionLogWindow?
    let date: Date

    init(window: ConnectionLogWindow, date: Date) {
        self.window = window
        self.date = date
    }
}

/// The file dialog answered: the file chosen (or none: cancelled).
private let chosenSaveFile: GAsyncReadyCallback = { source, result, data in
    let (dialog, answer, request) = (Int(bitPattern: source), Int(bitPattern: result), Int(bitPattern: data))
    MainActor.assumeIsolated {
        guard let data = UnsafeMutableRawPointer(bitPattern: request) else { return }
        let request = Unmanaged<SaveRequest>.fromOpaque(data).takeRetainedValue()
        guard
            let file = gtk_file_dialog_save_finish(
                OpaquePointer(bitPattern: dialog), OpaquePointer(bitPattern: answer), nil)
        else { return }
        defer { g_object_unref(UnsafeMutableRawPointer(file)) }
        guard let path = g_file_get_path(file) else { return }
        defer { g_free(path) }
        request.window?.saveLog(to: URL(filePath: String(cString: path)), at: request.date)
    }
}
