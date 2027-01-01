import Foundation
import Testing

@testable import DistantoKit

struct AppDirectoriesTests {
    #if os(macOS)
        static let standardData = "/Library/Application Support/Distanto/"
    #else
        static let standardData = "/.config/distanto/"
    #endif

    @Test func usesTheStandardDirectoryByDefault() throws {
        let url = try AppDirectories.data(environment: [:])
        #expect(url.path(percentEncoded: false).hasSuffix(Self.standardData))
    }

    /// Only Debug builds (UI tests) honour the override; a release build always uses the user's data.
    @Test func usesTheOverrideOnlyInDebugBuilds() throws {
        let url = try AppDirectories.data(environment: [AppDirectories.dataDirectoryVariable: "/tmp/cg-ui-test"])
        #if DEBUG
            #expect(url.path(percentEncoded: false) == "/tmp/cg-ui-test/")
        #else
            #expect(url.path(percentEncoded: false).hasSuffix(Self.standardData))
        #endif
    }

    @Test func ignoresARelativeOverride() throws {
        let url = try AppDirectories.data(environment: [AppDirectories.dataDirectoryVariable: "relative/dir"])
        #expect(url.path(percentEncoded: false).hasSuffix(Self.standardData))
    }

    private func permissions(_ url: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[.posixPermissions] as? Int
    }

    /// Others cannot open Distanto's folders, whatever the `umask` is, nor those an older version left open.
    @Test func foldersAreOnlyForTheUser() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "private-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        let new = root.appending(path: "distanto/logs")
        try AppDirectories.createPrivate(new)
        #expect(try permissions(new) == 0o700 && permissions(new.deletingLastPathComponent()) == 0o700)
        let open: [FileAttributeKey: Any] = [.posixPermissions: 0o775]
        try files.setAttributes(open, ofItemAtPath: new.path(percentEncoded: false))
        let (url, handle) = try SessionLogFiles(directory: new).startNew()
        try handle.close()
        #expect(try permissions(new) == 0o700 && files.fileExists(atPath: url.path(percentEncoded: false)))
        try files.setAttributes(open, ofItemAtPath: new.path(percentEncoded: false))
        try ProfileStore(fileURL: new.appending(path: "profiles.json")).save(profiles: [], selectedID: nil)
        #expect(try permissions(new) == 0o700)
        AppDirectories.makePrivate(root.appending(path: "missing"))  // nothing to do
    }

    #if !os(macOS)
        /// XDG base directories: an absolute variable wins, a relative one is ignored.
        @Test func followsTheXDGBaseDirectories() throws {
            let config = try AppDirectories.data(environment: ["XDG_CONFIG_HOME": "/srv/config"])
            #expect(config.path() == "/srv/config/distanto/")
            let relative = try AppDirectories.data(environment: ["XDG_CONFIG_HOME": "config"])
            #expect(relative.path().hasSuffix(Self.standardData))
            let state = AppDirectories.logs(environment: ["XDG_STATE_HOME": "/srv/state"])
            #expect(state.path() == "/srv/state/distanto/logs/")
            let home = AppDirectories.logs(environment: ["HOME": "/home/example"])
            #expect(home.path() == "/home/example/.local/state/distanto/logs/")
            let data = try AppDirectories.data(environment: ["HOME": "/home/example"])
            #expect(data.path() == "/home/example/.config/distanto/")
        }
    #endif
}

extension AppModelTests {
    /// The folders an older version left open to others are closed when the app starts.
    @Test(.usesPreferences) func theFoldersAreClosedAtTheStart() throws {
        defer { cleanUp() }
        let files = FileManager.default
        let logs = directory.appending(path: "logs")
        try files.createDirectory(at: logs, withIntermediateDirectories: true)
        for folder in [directory, logs] {
            try files.setAttributes([.posixPermissions: 0o775], ofItemAtPath: folder.path(percentEncoded: false))
        }
        _ = model()
        for folder in [directory, logs] {
            let attributes = try files.attributesOfItem(atPath: folder.path(percentEncoded: false))
            #expect(attributes[.posixPermissions] as? Int == 0o700)
        }
    }
}
