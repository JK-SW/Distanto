import DistantoKit
import Foundation
import Testing

/// Preferences held in memory, by domain.
private final class MemoryPreferences: RenameMigration.Preferences {
    var domains: [String: [String: Any]] = [:]

    func persistentDomain(forName domainName: String) -> [String: Any]? { domains[domainName] }
    func setPersistentDomain(_ domain: [String: Any], forName domainName: String) { domains[domainName] = domain }
    func removePersistentDomain(forName domainName: String) { domains[domainName] = nil }
    func synchronize(domainName _: String) {}
}

struct RenameMigrationTests {
    private let files = FileManager.default
    private let home: URL
    private let migration: RenameMigration

    init() throws {
        home = FileManager.default.temporaryDirectory.appending(path: "rename-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        migration = RenameMigration(home: home, name: "Distanto", bundleID: "io.github.jk-sw.distanto")
    }

    private func path(_ relative: String) -> URL { home.appending(path: relative) }

    private func write(_ text: String, to relative: String) throws {
        let url = path(relative)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func read(_ relative: String) throws -> String {
        try String(contentsOf: path(relative), encoding: .utf8)
    }

    private func exists(_ relative: String) -> Bool {
        files.fileExists(atPath: path(relative).path(percentEncoded: false))
    }

    @Test func nothingToDoOnAFreshInstall() throws {
        defer { try? files.removeItem(at: home) }
        let preferences = MemoryPreferences()
        let report = migration.run(preferences: preferences)
        #expect(report == RenameMigration.Report())
        #expect(!report.tookOver)
        #expect(preferences.domains.isEmpty)
    }

    @Test func takesOverPreferencesDataAndLogs() throws {
        defer { try? files.removeItem(at: home) }
        let preferences = MemoryPreferences()
        preferences.domains[RenameMigration.formerBundleID] = ["ConfirmDisconnect": false, "SULastCheckTime": 1]
        preferences.domains["io.github.jk-sw.cardgate.session"] = ["x": 1]
        try write("{}", to: "Library/Application Support/CardGate/profiles.json")
        try write("pem", to: "Library/Application Support/CardGate/FreeRDP/freerdp/server/pc_3389.pem")
        try write("log", to: "Library/Logs/CardGate/last-session.log")
        try write("cache", to: "Library/Caches/io.github.jk-sw.cardgate/Cache.db")
        try write("state", to: "Library/Saved Application State/io.github.jk-sw.cardgate.savedState/data.data")
        try write("{}", to: "Library/Preferences/io.github.jk-sw.cardgate.plist")

        let report = migration.run(preferences: preferences)

        #expect(report.tookOver)
        #expect(report.problems.isEmpty)
        #expect(try read("Library/Application Support/Distanto/profiles.json") == "{}")
        #expect(try read("Library/Application Support/Distanto/FreeRDP/freerdp/server/pc_3389.pem") == "pem")
        #expect(try read("Library/Logs/Distanto/last-session.log") == "log")
        #expect(!exists("Library/Application Support/CardGate"))
        #expect(!exists("Library/Logs/CardGate"))
        #expect(!exists("Library/Caches/io.github.jk-sw.cardgate"))
        #expect(!exists("Library/Saved Application State/io.github.jk-sw.cardgate.savedState"))
        #expect(!exists("Library/Preferences/io.github.jk-sw.cardgate.plist"))
        #expect(preferences.domains[RenameMigration.formerBundleID] == nil)
        #expect(preferences.domains["io.github.jk-sw.cardgate.session"] == nil)
        let current = try #require(preferences.domains["io.github.jk-sw.distanto"])
        #expect(current["ConfirmDisconnect"] as? Bool == false)
        #expect(current[RenameMigration.noticeKey] as? Bool == true)
    }

    @Test func neverOverwritesNorDeletes() throws {
        defer { try? files.removeItem(at: home) }
        let preferences = MemoryPreferences()
        preferences.domains[RenameMigration.formerBundleID] = ["ConfirmDisconnect": false, "Old": 1]
        preferences.domains["io.github.jk-sw.distanto"] = ["ConfirmDisconnect": true]
        try write("old", to: "Library/Application Support/CardGate/profiles.json")
        try write("old krb5", to: "Library/Application Support/CardGate/FreeRDP/krb5.conf")
        try write("pem", to: "Library/Application Support/CardGate/FreeRDP/freerdp/server/pc_3389.pem")
        try write("new", to: "Library/Application Support/Distanto/profiles.json")
        try write("new krb5", to: "Library/Application Support/Distanto/FreeRDP/krb5.conf")

        let report = migration.run(preferences: preferences)

        #expect(report.problems.isEmpty)
        let support = "Library/Application Support/Distanto"
        #expect(try read("\(support)/profiles.json") == "new")
        #expect(try read("\(support)/FreeRDP/krb5.conf") == "new krb5")
        // Merged folder by folder: the computer's certificate is there.
        #expect(try read("\(support)/FreeRDP/freerdp/server/pc_3389.pem") == "pem")
        // What the new name already had: kept aside, not deleted.
        let aside = "\(support)/\(RenameMigration.keptAsideName)"
        #expect(try read("\(aside)/profiles.json") == "old")
        #expect(try read("\(aside)/FreeRDP/krb5.conf") == "old krb5")
        #expect(!exists("\(aside)/FreeRDP/freerdp"))
        #expect(report.keptAside.count == 1)
        #expect(!exists("Library/Application Support/CardGate"))
        let current = try #require(preferences.domains["io.github.jk-sw.distanto"])
        #expect(current["ConfirmDisconnect"] as? Bool == true)
        #expect(current["Old"] as? Int == 1)
    }

    @Test func movesADanglingLink() throws {
        defer { try? files.removeItem(at: home) }
        let link = path("Library/Application Support/CardGate/FreeRDP/krb5-plugins")
        try files.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createSymbolicLink(at: link, withDestinationURL: URL(filePath: "/nonexistent/CardGate.app"))

        let report = migration.run(preferences: MemoryPreferences())

        #expect(report.problems.isEmpty)
        let moved = path("Library/Application Support/Distanto/FreeRDP/krb5-plugins").path(percentEncoded: false)
        #expect(try files.destinationOfSymbolicLink(atPath: moved) == "/nonexistent/CardGate.app")
    }

    @Test func runsOnlyOnce() throws {
        defer { try? files.removeItem(at: home) }
        let preferences = MemoryPreferences()
        preferences.domains[RenameMigration.formerBundleID] = ["A": 1]
        try write("{}", to: "Library/Application Support/CardGate/profiles.json")
        #expect(migration.run(preferences: preferences).tookOver)

        var current = preferences.domains["io.github.jk-sw.distanto"] ?? [:]
        current[RenameMigration.noticeKey] = nil
        preferences.domains["io.github.jk-sw.distanto"] = current
        let again = migration.run(preferences: preferences)

        #expect(again == RenameMigration.Report())
        #expect(preferences.domains["io.github.jk-sw.distanto"]?[RenameMigration.noticeKey] == nil)
    }

    @Test func findsOnlyTheFormerApp() throws {
        defer { try? files.removeItem(at: home) }
        func makeApp(_ relative: String, identifier: String) throws {
            let plist = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": identifier, "CFBundlePackageType": "APPL"],
                format: .xml, options: 0)
            let contents = path(relative).appending(path: "Contents")
            try files.createDirectory(at: contents, withIntermediateDirectories: true)
            try plist.write(to: contents.appending(path: "Info.plist"))
        }
        try makeApp("Apps/CardGate.app", identifier: RenameMigration.formerBundleID)
        try makeApp("Apps/Distanto.app", identifier: "io.github.jk-sw.distanto")
        try makeApp("Applications/CardGate.app", identifier: "com.example.other")

        let found = RenameMigration.formerApps(
            besides: path("Apps/Distanto.app"), applicationFolders: [path("Applications")])

        #expect(found.map(\.lastPathComponent) == ["CardGate.app"])
        #expect(found.first?.deletingLastPathComponent().lastPathComponent == "Apps")
    }
}
