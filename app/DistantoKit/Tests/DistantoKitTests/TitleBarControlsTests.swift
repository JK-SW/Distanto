import DistantoKit
import Foundation
import Testing

struct TitleBarControlsTests {
    /// The connection bar writes percentages as the connection settings do (patch 0030).
    @Test func percentFormat() {
        let english = TitleBarControls.Bar.percentFormat(locale: Locale(identifier: "en_US"))
        let czech = TitleBarControls.Bar.percentFormat(locale: Locale(identifier: "cs_CZ"))
        #expect(english == "%u%")
        #expect(czech == ProfileEditor.percent(100, locale: Locale(identifier: "cs_CZ")).replacing("100", with: "%u"))
        #expect(czech != english, "a space before the sign in Czech")
    }
}
