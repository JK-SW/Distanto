public import Foundation

/// Moves what the app kept under its former name to the current one, once, at launch.
///
/// The app was called CardGate (bundle ID `io.github.jk-sw.cardgate`). A transitional update of
/// CardGate installs the renamed app next to itself and starts it; the renamed app then takes over
/// the preferences, connections, certificates and logs and removes what is left of the old name.
/// Every step is safe to repeat: what the current name already has is never overwritten, and the
/// old copy is removed only after its contents reached the new place.
public struct RenameMigration: Sendable {
    /// Former name and bundle identifiers (the app, its session helper, its PIN prompt).
    public static let formerName = "CardGate"
    public static let formerBundleID = "io.github.jk-sw.cardgate"
    static let formerHelperBundleIDs = [formerBundleID + ".session"]

    /// Preferences key set when something was taken over, so the app explains the new name once.
    public static let noticeKey = "RenameNoticePending"

    /// The user's home directory (`~`); the libraries below it are derived from it.
    public let home: URL
    /// Name of the data and log directories now (`Application Support/<name>`, `Logs/<name>`).
    public let name: String
    /// Bundle identifier now: the preferences domain the old one is merged into.
    public let bundleID: String

    public init(home: URL, name: String, bundleID: String) {
        self.home = home
        self.name = name
        self.bundleID = bundleID
    }

    /// What `run` did, for the app's log.
    public struct Report: Equatable, Sendable {
        /// The former preferences were taken over.
        public var preferences = false
        /// Directories whose contents moved (old → new).
        public var moved: [String] = []
        /// Where former items went that the new name already had (kept, never deleted).
        public var keptAside: [String] = []
        /// What was removed (directories and files of the old name).
        public var removed: [String] = []
        /// What could not be done, as text for the log; the app keeps working.
        public var problems: [String] = []

        public init() {}

        /// Something of the old name was found: the user should hear about the new name.
        public var tookOver: Bool { preferences || !moved.isEmpty }
    }

    /// The preferences of an app (`persistentDomain` of `UserDefaults`), so tests can use their own.
    public protocol Preferences {
        func persistentDomain(forName domainName: String) -> [String: Any]?
        func setPersistentDomain(_ domain: [String: Any], forName domainName: String)
        func removePersistentDomain(forName domainName: String)
        /// Writes pending changes of the domain to disk now (the preferences daemon writes later).
        func synchronize(domainName: String)
    }

    /// Takes over the old preferences and files. Returns quickly when there is nothing to do.
    public func run(preferences: some Preferences, fileManager: FileManager = .default) -> Report {
        var report = Report()
        report.preferences = takeOverPreferences(preferences)
        let library = home.appending(path: "Library", directoryHint: .isDirectory)
        for folder in ["Application Support", "Logs"] {
            let parent = library.appending(path: folder, directoryHint: .isDirectory)
            merge(
                parent.appending(path: Self.formerName, directoryHint: .isDirectory),
                into: parent.appending(path: name, directoryHint: .isDirectory),
                fileManager: fileManager, report: &report)
        }
        for leftover in leftovers(in: library) {
            remove(leftover, fileManager: fileManager, report: &report)
        }
        for helper in Self.formerHelperBundleIDs {
            preferences.removePersistentDomain(forName: helper)
        }
        // Removing a domain leaves an empty file behind. It is removed once the daemon wrote the
        // domain; the daemon may still write the empty file again later, which is harmless (an
        // empty domain is never taken over).
        for identifier in [Self.formerBundleID] + Self.formerHelperBundleIDs
        where preferences.persistentDomain(forName: identifier)?.isEmpty ?? true {
            preferences.synchronize(domainName: identifier)
            let file = library.appending(path: "Preferences/\(identifier).plist")
            remove(file, fileManager: fileManager, report: &report)
        }
        if report.tookOver {
            var current = preferences.persistentDomain(forName: bundleID) ?? [:]
            current[Self.noticeKey] = true
            preferences.setPersistentDomain(current, forName: bundleID)
        }
        return report
    }

    /// Merges the old preferences into the current ones (a current value wins) and deletes them.
    private func takeOverPreferences(_ preferences: some Preferences) -> Bool {
        guard let old = preferences.persistentDomain(forName: Self.formerBundleID), !old.isEmpty else {
            return false
        }
        var merged = old
        merged.merge(preferences.persistentDomain(forName: bundleID) ?? [:]) { _, current in current }
        preferences.setPersistentDomain(merged, forName: bundleID)
        preferences.removePersistentDomain(forName: Self.formerBundleID)
        return true
    }

    /// Name of the folder (inside the new directory) for former items the new name already had.
    public static let keptAsideName = formerName + " (before the rename)"

    /// Moves `old` to `new`. When both exist, merges folder by folder; a former item the new name
    /// already has is never deleted: what is left of `old` goes to `keptAsideName` in `new`.
    private func merge(_ old: URL, into new: URL, fileManager: FileManager, report: inout Report) {
        guard exists(old, fileManager) else { return }
        do {
            try moveMissing(old, to: new, fileManager: fileManager)
            report.moved.append(old.path(percentEncoded: false))
            guard exists(old, fileManager) else { return }
            var aside = new.appending(path: Self.keptAsideName, directoryHint: .isDirectory)
            var counter = 2
            while exists(aside, fileManager) {
                aside = new.appending(path: "\(Self.keptAsideName) \(counter)", directoryHint: .isDirectory)
                counter += 1
            }
            try fileManager.moveItem(at: old, to: aside)
            report.keptAside.append(aside.path(percentEncoded: false))
        } catch {
            report.problems.append("cannot move \(old.path(percentEncoded: false)): \(error.localizedDescription)")
        }
    }

    /// Moves `old` to `new` when `new` does not exist, or the items of folder `old` into folder
    /// `new` one by one (recursively); removes a folder of `old` once it is empty. A conflict
    /// (both exist and are not both folders) leaves the former item where it is.
    private func moveMissing(_ old: URL, to new: URL, fileManager: FileManager) throws {
        guard exists(new, fileManager) else {
            try fileManager.moveItem(at: old, to: new)
            return
        }
        guard isFolder(old, fileManager), isFolder(new, fileManager) else { return }
        for item in try fileManager.contentsOfDirectory(at: old, includingPropertiesForKeys: nil) {
            try moveMissing(item, to: new.appending(path: item.lastPathComponent), fileManager: fileManager)
        }
        if try fileManager.contentsOfDirectory(atPath: old.path(percentEncoded: false)).isEmpty {
            try fileManager.removeItem(at: old)
        }
    }

    /// A real folder, not a link to one.
    private func isFolder(_ url: URL, _ fileManager: FileManager) -> Bool {
        let attributes = try? fileManager.attributesOfItem(atPath: url.path(percentEncoded: false))
        return attributes?[.type] as? FileAttributeType == .typeDirectory
    }

    /// Caches, network storage and saved window state of the old bundle identifiers.
    func leftovers(in library: URL) -> [URL] {
        ([Self.formerBundleID] + Self.formerHelperBundleIDs)
            .flatMap { identifier in
                [
                    library.appending(path: "Caches/\(identifier)"),
                    library.appending(path: "HTTPStorages/\(identifier)"),
                    library.appending(path: "HTTPStorages/\(identifier).binarycookies"),
                    library.appending(path: "Saved Application State/\(identifier).savedState"),
                ]
            }
    }

    private func remove(_ url: URL, fileManager: FileManager, report: inout Report) {
        guard exists(url, fileManager) else { return }
        do {
            try fileManager.removeItem(at: url)
            report.removed.append(url.path(percentEncoded: false))
        } catch {
            report.problems.append("cannot remove \(url.path(percentEncoded: false)): \(error.localizedDescription)")
        }
    }

    private func exists(_ url: URL, _ fileManager: FileManager) -> Bool {
        // A dangling symbolic link (the Kerberos plugins link) still counts.
        (try? fileManager.attributesOfItem(atPath: url.path(percentEncoded: false))) != nil
    }

    /// `/Applications` and `~/Applications`.
    public static func applicationFolders(home: URL) -> [URL] {
        [URL(filePath: "/Applications", directoryHint: .isDirectory), home.appending(path: "Applications")]
    }

    /// Copies of the old app (`CardGate.app` with the former bundle ID) that can go to the Trash:
    /// next to the running app and in the Applications folders.
    public static func formerApps(besides app: URL, applicationFolders: [URL]) -> [URL] {
        let candidates = ([app.deletingLastPathComponent()] + applicationFolders)
            .map { $0.appending(path: formerName + ".app", directoryHint: .isDirectory).standardizedFileURL }
        var seen = Set<String>()
        return candidates.filter { url in
            seen.insert(url.path(percentEncoded: false)).inserted
                && Bundle(url: url)?.bundleIdentifier == formerBundleID
        }
    }
}

// The rename from CardGate concerns only macOS installations.
#if os(macOS)
    extension UserDefaults: RenameMigration.Preferences {
        public func synchronize(domainName: String) {
            CFPreferencesAppSynchronize(domainName as CFString)
        }
    }
#endif
