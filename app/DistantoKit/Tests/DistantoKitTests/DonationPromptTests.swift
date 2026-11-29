import DistantoKit
import Foundation
import Testing

struct DonationPromptTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400

    @Test(.usesPreferences) func offeredOnlyAfterEnoughConnectionsAndDays() throws {
        let (defaults, name) = try TestDefaults.make()
        defer { TestDefaults.remove(name) }
        let prompt = DonationPrompt(defaults: defaults)
        for _ in 1..<DonationPrompt.requiredConnections {
            prompt.recordSuccessfulConnection(at: start)
        }
        #expect(!prompt.isDue(at: start.addingTimeInterval(30 * day)))  // one connection short
        prompt.recordSuccessfulConnection(at: start.addingTimeInterval(day))
        #expect(!prompt.isDue(at: start.addingTimeInterval(6 * day)))  // too early
        #expect(prompt.isDue(at: start.addingTimeInterval(7 * day)))
    }

    @Test(.usesPreferences) func neverAgainAfterClosing() throws {
        let (defaults, name) = try TestDefaults.make()
        defer { TestDefaults.remove(name) }
        let prompt = DonationPrompt(defaults: defaults)
        for _ in 0..<DonationPrompt.requiredConnections { prompt.recordSuccessfulConnection(at: start) }
        prompt.finish()
        prompt.recordSuccessfulConnection(at: start)
        #expect(!prompt.isDue(at: start.addingTimeInterval(100 * day)))
    }

    @Test(.usesPreferences) func administratorsCanTurnItOff() throws {
        let (defaults, name) = try TestDefaults.make()
        defer { TestDefaults.remove(name) }
        let prompt = DonationPrompt(defaults: defaults)
        for _ in 0..<DonationPrompt.requiredConnections { prompt.recordSuccessfulConnection(at: start) }
        defaults.set(true, forKey: DonationPrompt.disabledKey)
        #expect(!prompt.isDue(at: start.addingTimeInterval(100 * day)))
    }

    @Test func linksPointToTheProject() {
        #expect(ProjectLinks.sourceCode.host() == "github.com")
        #expect(ProjectLinks.donation.scheme == "https")
    }

    @Test(arguments: [
        ("cs", "navod.cs.md"), ("sk", "navod.sk.md"), ("en", "user-guide.en.md"), ("de", "user-guide.en.md"),
        (nil, "user-guide.en.md"),
    ])
    func userGuideMatchesTheAppLanguage(language: String?, file: String) {
        let url = ProjectLinks.userGuide(language: language)
        #expect(url.absoluteString == "https://github.com/JK-SW/Distanto/blob/main/docs/\(file)")
    }
}
