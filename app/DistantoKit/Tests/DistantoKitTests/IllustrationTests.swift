import Foundation
import Testing

@testable import DistantoKit

#if canImport(FoundationXML)
    import FoundationXML
#endif

/// The app's picture, which macOS draws in a Canvas and Linux as SVG from the same description.
struct IllustrationTests {
    @Test func theSVGIsAWellFormedPictureOfTheSameShapes() throws {
        for dark in [false, true] {
            let svg = Illustration.svg(dark: dark)
            #expect(XMLParser(data: Data(svg.utf8)).parse(), "dark: \(dark)")
            #expect(svg.hasPrefix(#"<svg xmlns="http://www.w3.org/2000/svg" width="132" height="104" "#))
            let shapes = Illustration.layers(dark: dark).flatMap(\.shapes)
            let drawn =
                svg.components(separatedBy: "<rect ").count - 1 + svg.components(separatedBy: "<path ").count - 1
            #expect(drawn == shapes.count)
            // The card is tilted; the lock's shackle goes over the top (SwiftUI's counterclockwise).
            #expect(svg.contains(#"<g transform="rotate(-8 104 70)">"#))
            #expect(svg.contains("M52 33 L52 29.6 A4 4 0 0 1 60 29.6 L60 33"))
        }
        #expect(Illustration.svg(dark: true) != Illustration.svg(dark: false))
    }

    @Test func numbersAreShortAndLocaleIndependent() {
        #expect(Illustration.number(6) == "6")
        #expect(Illustration.number(29.6) == "29.6")
        #expect(Illustration.number(-8) == "-8")
        #expect(Illustration.number(0.1400001) == "0.14")
    }
}
