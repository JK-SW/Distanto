import DistantoKit
import Testing

struct RenameBridgePlanTests {
    @Test func copiesWhenNothingIsThere() {
        #expect(RenameBridgePlan.decide(installedBuild: nil, carriedBuild: 120, running: false) == .copy)
    }

    @Test func keepsTheSameOrANewerBuild() {
        #expect(RenameBridgePlan.decide(installedBuild: 120, carriedBuild: 120, running: false) == .keep)
        #expect(RenameBridgePlan.decide(installedBuild: 130, carriedBuild: 120, running: false) == .keep)
    }

    @Test func replacesAnOlderBuild() {
        #expect(RenameBridgePlan.decide(installedBuild: 110, carriedBuild: 120, running: false) == .replace)
        // An app without a readable build number counts as build 0.
        #expect(RenameBridgePlan.decide(installedBuild: 0, carriedBuild: 120, running: false) == .replace)
    }

    @Test func neverTouchesARunningApp() {
        for installed in [nil, 110, 120, 130] {
            #expect(RenameBridgePlan.decide(installedBuild: installed, carriedBuild: 120, running: true) == .useRunning)
        }
    }

    @Test func readsTheBuildNumber() {
        #expect(RenameBridgePlan.build("120") == 120)
        #expect(RenameBridgePlan.build("1.2") == 0)
        #expect(RenameBridgePlan.build(nil) == 0)
        #expect(RenameBridgePlan.build(120) == 0)
    }
}
