import DistantoKit
import Foundation
import Testing

@testable import DistantoLinux

struct LinuxPathsTests {
    /// Installed as `/usr/bin/distanto`, the client is in `/usr/lib/distanto` (`scripts/common.sh`).
    @Test func theHelperIsNextToTheInstalledApp() {
        guard ProcessInfo.processInfo.environment["DISTANTO_HELPER"] == nil else { return }
        let helper = LinuxPaths.helper(executable: URL(filePath: "/usr/bin/distanto"))
        #expect(helper.standardizedFileURL.path(percentEncoded: false) == "/usr/lib/distanto/")
        #expect(
            FreeRDPCommand.LinuxHelper.client(in: helper).standardizedFileURL.path
                == "/usr/lib/distanto/bin/sdl-freerdp")
    }

    @MainActor @Test func theCatalogIsLookedForWhereItIsInstalled() {
        let locations = Texts.catalogLocations.map(\.standardizedFileURL.lastPathComponent)
        #expect(locations.allSatisfy { $0 == "Localizable.xcstrings" })
        #expect(Texts.catalogLocations.contains { $0.path(percentEncoded: false).contains("/share/distanto/") })
    }
}

struct LinuxLookTests {
    @Test func tonesUseLibadwaitasStyles() {
        let tones: [StatusTone] = [.success, .warning, .error, .info, .neutral]
        #expect(tones.map(\.styleClass) == ["success", "warning", "error", "accent", "dim-label"])
    }

    @Test func theLogHidesPrivateValues() {
        let line = LinuxLog.line(category: "app", level: .error, "Gateway \(hashed: "rdg.example.com") failed")
        #expect(line.hasPrefix("distanto[app] error: Gateway <hash: ") && line.hasSuffix("> failed\n"))
        #expect(!line.contains("example.com"))
        #expect(LinuxLog.writesInfo(environment: [:]))  // debug build: always
    }
}
