import Foundation

// Linux: the daily look for a newer released version and its notice (`NewVersionCheck`). The notice is
// on the selected connection's page; without a connection (just installed, so the newest version)
// there is none – on purpose.

extension AppModel {
    /// Asks once an hour whether a check for a newer version is due (`NewVersionCheck`: once a day);
    /// ends with the model.
    func checkForNewVersions(download: @escaping () async -> String?) {
        versionDownload = download
        versionChecks = Task { [weak self] in
            while !Task.isCancelled {
                // The model is held only during the check, not while sleeping; gone, the loop ends.
                guard await self?.checkForNewVersionIfDue() != nil else { return }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private func checkForNewVersionIfDue() async {
        guard let check = versionCheck, check.isDue(), let download = versionDownload else { return }
        let published = await download()
        check.record(published: published)
        // Only a version number reaches the log, never other text of the download.
        let shown = published.flatMap(NewVersionCheck.Version.init)?.description ?? "not found"
        logger.info("Newest released version: \(public: shown)")
        newVersion = check.newVersion
    }

    /// The notice about a newer version was closed (or its page opened): not shown again for it.
    public func finishNewVersionNotice(openingPage: Bool) {
        versionCheck?.dismiss()
        newVersion = versionCheck?.newVersion
        if openingPage { platform.open(NewVersionCheck.releasePage) }
    }

    /// The setting changed: the notice goes when the checks are turned off; turned on, a due check
    /// runs at once (not at the next hourly look).
    public func newVersionSettingChanged() {
        newVersion = versionCheck?.newVersion
        Task { [weak self] in await self?.checkForNewVersionIfDue() }
    }
}
