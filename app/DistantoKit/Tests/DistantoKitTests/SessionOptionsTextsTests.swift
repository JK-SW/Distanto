import Foundation
import Testing

@testable import DistantoKit

struct SessionOptionsTextsTests {
    @Test func theClientGetsTranslatedTexts() {
        #expect(
            DisconnectQuestion { $0.key }
                == DisconnectQuestion(
                    title: "Disconnect from the remote desktop?", detail: DisconnectQuestion.detail.key,
                    disconnect: SessionButton.disconnect.title.key, cancel: "Cancel"))
        #if os(macOS)
            let bar: TitleBarControls.Bar? = nil  // the title bar has the controls
        #else
            let bar = TitleBarControls.Bar(
                log: TitleBarControls.logShort.key, window: TitleBarControls.exitFullScreen.key,
                fullScreen: DisplaySettings.Mode.fullScreen.title.key,
                disconnect: SessionButton.disconnect.title.key, percent: "%u%")
        #endif
        #expect(
            TitleBarControls(locale: Locale(identifier: "en")) { $0.key }
                == TitleBarControls(
                    scale: "Scale of the remote desktop", smaller: "Smaller", larger: "Larger",
                    connectionScale: "Scale When Connected", log: LogWindow.title.key,
                    app: "Show Distanto", reconnecting: "Reconnecting…", bar: bar))
        #if os(macOS)
            #expect(DisconnectQuestion.detail.key == "You can turn off this question in Distanto → Settings.")
        #else
            #expect(DisconnectQuestion.detail.key == "You can turn off this question in the Distanto settings.")
        #endif
    }
}

extension AppCatalogTests {
    @Test func sessionTextsAreTranslated() throws {
        let catalog = try Self.catalog()
        for language in ["cs", "sk"] {
            let question = DisconnectQuestion { catalog.string($0, language: language) }
            let controls = TitleBarControls { catalog.string($0, language: language) }
            let english = DisconnectQuestion { catalog.string($0, language: "en") }
            #expect(question.title != english.title && question.detail != english.detail, "\(language)")
            #expect(controls.scale != "Scale of the remote desktop" && controls.smaller != "Smaller", "\(language)")
            let reason = catalog.string(SessionOptions.preventSleepReason, language: language)
            #expect(reason.hasSuffix("(Distanto)") && reason != SessionOptions.preventSleepReason.key, "\(language)")
            let states = [true, false].map { catalog.string(ProfileEditor.Section.openState($0), language: language) }
            #expect(states == (language == "cs" ? ["Zobrazeno", "Skryto"] : ["Zobrazené", "Skryté"]))
        }
    }
}
