import Testing

@testable import DistantoKit

/// The app's picture, which macOS draws in a Canvas and Linux with cairo from the same description.
struct IllustrationTests {
    @Test func theMonitorAndTheTiltedCardStayInsideThePicture() {
        for dark in [false, true] {
            let layers = Illustration.layers(dark: dark)
            #expect(layers.map(\.rotation) == [0, -8], "the card is tilted in front of the monitor")
            for case .roundedRect(let x, let y, let width, let height, _, _, _, _) in layers.flatMap(\.shapes) {
                #expect(x >= 0 && y >= 0 && x + width <= Illustration.width && y + height <= Illustration.height)
            }
        }
    }

    @Test func onlyTheStandAndTheCardFollowTheDarkStyle() {
        let light = Illustration.layers(dark: false)
        let dark = Illustration.layers(dark: true)
        #expect(light.map(\.shapes.count) == dark.map(\.shapes.count))
        let differing = zip(light.flatMap(\.shapes), dark.flatMap(\.shapes)).filter { $0 != $1 }
        #expect(differing.count == 2, "the monitor's stand and the card's face")
    }

    @Test func theMonitorTakesTheAccentAndTheCardKeepsItsColours() {
        let red = Illustration.Color(red: 0.9, green: 0.2, blue: 0.2)
        let blue = Illustration.layers(dark: false)
        let accented = Illustration.layers(dark: false, accent: red)
        #expect(blue[1] == accented[1], "the card is white with a gold chip whatever the accent")
        guard
            case .roundedRect(_, _, _, _, _, .verticalGradient(let top, let bottom, _, _), _, _) =
                accented[0].shapes.first
        else {
            Issue.record("the monitor is a gradient")
            return
        }
        // Lighter and darker shades of red.
        #expect(top.red > bottom.red && top.red > top.green && bottom.red > bottom.blue)
        #expect(blue[0] != accented[0])
    }
}
