import Foundation
import Testing

@testable import DistantoKit

struct NewVersionCheckTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400

    @Test func versionsCompareByNumbers() throws {
        typealias Version = NewVersionCheck.Version
        let version = { (text: String) throws -> Version in try #require(Version(text)) }
        #expect(try version("0.10.0") > version("0.9.9"))
        #expect(try version("1.0") == version("1.0.0"))
        #expect(try version("0.8.1\n") > version("0.8.0"))
        #expect(try version(" 0.8.1 ").description == "0.8.1")
        for text in ["development", "", "1", "1..2", "1.2.x", "-1.2", "+1.2", "1.2.3.4.5", "1.٢", "<html>"] {
            #expect(Version(text) == nil, "\(text)")
        }
    }

    @Test(.usesPreferences) func checksOnceADayWhenOn() throws {
        let (defaults, name) = try TestDefaults.make()
        defer { TestDefaults.remove(name) }
        let check = NewVersionCheck(defaults: defaults, currentVersion: "0.8.1")
        #expect(check.isDue(at: start))
        check.record(published: nil, at: start)  // a failed download waits a day too
        #expect(!check.isDue(at: start.addingTimeInterval(day - 1)))
        #expect(check.isDue(at: start.addingTimeInterval(day)))
        #expect(check.isDue(at: start.addingTimeInterval(-60)))  // the clock went back
        defaults.set(false, forKey: NewVersionCheck.enabledKey)
        #expect(!check.isDue(at: start.addingTimeInterval(2 * day)))
    }

    @Test(.usesPreferences) func buildFromTheSourcesNeverChecks() throws {
        let (defaults, name) = try TestDefaults.make()
        defer { TestDefaults.remove(name) }
        let check = NewVersionCheck(defaults: defaults, currentVersion: "development")
        #expect(!check.isDue(at: start))
        check.record(published: "9.0.0", at: start)
        #expect(check.newVersion == nil)
    }

    @Test(.usesPreferences) func toldOncePerNewerVersion() throws {
        let (defaults, name) = try TestDefaults.make()
        defer { TestDefaults.remove(name) }
        let check = NewVersionCheck(defaults: defaults, currentVersion: "0.8.1")
        check.record(published: "0.8.1\n", at: start)
        #expect(check.newVersion == nil)  // the same version
        check.record(published: "not a version", at: start)
        #expect(check.newVersion == nil)
        check.record(published: "0.9.0\n", at: start)
        #expect(check.newVersion == "0.9.0")
        check.dismiss()
        #expect(check.newVersion == nil)
        check.record(published: "0.9.0", at: start.addingTimeInterval(day))
        #expect(check.newVersion == nil)  // closed for this version
        check.record(published: "0.9.1", at: start.addingTimeInterval(2 * day))
        #expect(check.newVersion == "0.9.1")
        defaults.set(false, forKey: NewVersionCheck.enabledKey)
        #expect(check.newVersion == nil)  // turned off: the notice goes
    }

    @Test(.usesPreferences) func updatedAppForgetsAnOlderVersion() throws {
        let (defaults, name) = try TestDefaults.make()
        defer { TestDefaults.remove(name) }
        NewVersionCheck(defaults: defaults, currentVersion: "0.8.1").record(published: "0.9.0", at: start)
        #expect(NewVersionCheck(defaults: defaults, currentVersion: "0.9.0").newVersion == nil)
    }

    @Test func noticeTextsAreInTheCatalog() {
        #expect(NewVersionNotice.message("0.9.0").key == "Distanto %@ is available.")
        #expect(NewVersionNotice.message("0.9.0").arguments == [.text("0.9.0")])
    }
}
