public import Foundation

// MARK: - Remote Desktop files

extension AppModel {
    /// Opens the editor pre-filled from an `.rdp` file; the user confirms with Save. (A file chosen
    /// in a sandboxed app's file dialog must be accessible while this runs.)
    public func importRDP(from url: URL) {
        guard !isBusy else { return }  // chosen while a connection started meanwhile
        // Linux: a file opened from outside filled the editor while Import's file dialog was open.
        guard editing == nil else { return report(.rdpWhileEditing) }
        do {
            let name = url.deletingPathExtension().lastPathComponent
            let profile = try RDPFile(contentsOf: url).makeProfile(name: name)
            editing = ProfileEditor(importing: profile, keepSessionActiveAvailable: keepSessionActiveAvailable)
        } catch {
            logger.error("Cannot import \(hashed: url.lastPathComponent): \(private: error)")
            alert = .rdpUnreadable
        }
    }

    /// A chosen file that cannot be read as a local file (on Linux one in a network location
    /// without a local path): the same alert as for an unreadable file.
    public func cannotImportRDP(named name: String) {
        guard !isBusy else { return }
        logger.error("Cannot import \(hashed: name): not a local file")
        alert = .rdpUnreadable
    }

    /// A file opened with the app from outside (double-click, Open With): read into the editor as
    /// Import does. The menu's Import is disabled during a connection and behind the editor, a
    /// double-click is not: then the user is told why the file did not open.
    public func open(rdpFile url: URL) {
        guard canOpenRDPFile() else { return }
        importRDP(from: url)
    }

    /// The same for a file without a local path (Linux: a network location).
    public func openRDPFile(notLocalNamed name: String) {
        guard canOpenRDPFile() else { return }
        cannotImportRDP(named: name)
    }

    private func canOpenRDPFile() -> Bool {
        if isBusy {
            report(.rdpDuringConnection)
        } else if editing != nil {
            report(.rdpWhileEditing)
        } else {
            isImportingRDP = false  // the file dialog of Import, if it was open
            return true
        }
        return false
    }

    /// Why a file did not open: unless another alert waits (it matters more than a file to open again).
    private func report(_ problem: AppAlert) {
        if alert == nil { alert = problem }
    }
}
