import DistantoKit
import Foundation
import Testing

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
