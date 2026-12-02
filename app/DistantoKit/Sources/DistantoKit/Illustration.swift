import Foundation

/// The app's picture (the welcome screen, a connection's overview): a monitor with a lock and a
/// smart card tilted in front of it. The monitor takes the system's accent colour (like the buttons
/// next to it), the card stays white with a gold chip. Both apps draw it from this description –
/// macOS in a SwiftUI Canvas, Linux with cairo – so it looks the same.
public enum Illustration {
    /// The coordinates' extent; the picture keeps this aspect ratio.
    public static let width = 132.0
    public static let height = 104.0

    public struct Color: Equatable, Sendable {
        public let red: Double
        public let green: Double
        public let blue: Double
        public var opacity = 1.0

        public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
            self.red = red
            self.green = green
            self.blue = blue
            self.opacity = opacity
        }

        /// Towards `other` by `amount` (0 = this colour, 1 = `other`).
        func mixed(with other: Color, by amount: Double) -> Color {
            Color(
                red: red + (other.red - red) * amount, green: green + (other.green - green) * amount,
                blue: blue + (other.blue - blue) * amount, opacity: opacity)
        }
    }

    public struct Point: Equatable, Sendable {
        public let x: Double
        public let y: Double
    }

    public enum Fill: Equatable, Sendable {
        case color(Color)
        /// From `top` at y `startY` to `bottom` at y `endY`.
        case verticalGradient(top: Color, bottom: Color, startY: Double, endY: Double)
    }

    public enum Step: Equatable, Sendable {
        case move(Point)
        case line(Point)
        /// As SwiftUI's `Path.addArc` (degrees, y pointing down, `clockwise` as SwiftUI counts it:
        /// `false` goes towards larger angles, as cairo's `cairo_arc`).
        case arc(center: Point, radius: Double, start: Double, end: Double, clockwise: Bool)
    }

    public enum Shape: Equatable, Sendable {
        case roundedRect(
            x: Double, y: Double, width: Double, height: Double, radius: Double, fill: Fill, stroke: Color?,
            lineWidth: Double)
        case lines([Step], color: Color, width: Double, roundCaps: Bool)
    }

    /// Shapes drawn together, turned by `rotation` degrees around `pivot`.
    public struct Layer: Equatable, Sendable {
        public let rotation: Double
        public let pivot: Point
        public let shapes: [Shape]
    }

    static let white = Color(red: 1, green: 1, blue: 1)
    static let black = Color(red: 0, green: 0, blue: 0)
    /// Without a system accent: the blue of the app's icon.
    public static let defaultAccent = Color(red: 0.16, green: 0.48, blue: 0.97)
    static let gold = Color(red: 0.91, green: 0.71, blue: 0.29)
    static let goldLine = Color(red: 0.73, green: 0.53, blue: 0.16)
    static let paleLine = Color(red: 0.84, green: 0.86, blue: 0.9)

    /// - Parameter accent: the system's accent colour (opaque); the monitor's gradient and stand
    ///   are its lighter and darker shades.
    public static func layers(dark: Bool, accent: Color = defaultAccent) -> [Layer] {
        [Layer(rotation: 0, pivot: Point(x: 0, y: 0), shapes: monitor(dark: dark, accent: accent))]
            // The smart card, slightly tilted in front of the monitor.
            + [Layer(rotation: -8, pivot: Point(x: 104, y: 70), shapes: card(dark: dark))]
    }

    private static func monitor(dark: Bool, accent: Color) -> [Shape] {
        let accent = Color(red: accent.red, green: accent.green, blue: accent.blue)
        let top = accent.mixed(with: white, by: 0.1)
        let bottom = accent.mixed(with: black, by: 0.3)
        // On a dark background the stand is lighter, else it would disappear.
        let stand = dark ? accent.mixed(with: white, by: 0.15) : bottom
        return [
            .roundedRect(
                x: 6, y: 6, width: 100, height: 68, radius: 10,
                fill: .verticalGradient(top: top, bottom: bottom, startY: 6, endY: 74), stroke: nil,
                lineWidth: 0),
            .roundedRect(
                x: 14, y: 14, width: 84, height: 52, radius: 5,
                fill: .color(Color(red: 1, green: 1, blue: 1, opacity: 0.14)), stroke: nil, lineWidth: 0),
            .lines(
                [
                    .move(Point(x: 44, y: 92)), .line(Point(x: 68, y: 92)),
                    .move(Point(x: 56, y: 74)), .line(Point(x: 56, y: 92)),
                ], color: stand, width: 6, roundCaps: true),
            // The lock on the screen.
            .roundedRect(
                x: 49, y: 33, width: 14, height: 12, radius: 2.4, fill: .color(white), stroke: nil, lineWidth: 0),
            .lines(
                [
                    .move(Point(x: 52, y: 33)), .line(Point(x: 52, y: 29.6)),
                    .arc(center: Point(x: 56, y: 29.6), radius: 4, start: 180, end: 0, clockwise: false),
                    .line(Point(x: 60, y: 33)),
                ], color: white, width: 2.6, roundCaps: false),
        ]
    }

    private static func card(dark: Bool) -> [Shape] {
        [
            .roundedRect(
                x: 78, y: 52, width: 48, height: 31, radius: 5,
                fill: .color(dark ? Color(red: 0.96, green: 0.96, blue: 0.96) : white),
                stroke: dark ? Color(red: 0.36, green: 0.36, blue: 0.36) : paleLine, lineWidth: 1.2),
            .roundedRect(x: 84, y: 61, width: 12, height: 10, radius: 2, fill: .color(gold), stroke: nil, lineWidth: 0),
            .lines(
                [
                    .move(Point(x: 84, y: 66)), .line(Point(x: 96, y: 66)),
                    .move(Point(x: 90, y: 61)), .line(Point(x: 90, y: 71)),
                ], color: goldLine, width: 0.9, roundCaps: false),
            .roundedRect(
                x: 101, y: 62, width: 19, height: 3, radius: 1.5, fill: .color(paleLine), stroke: nil, lineWidth: 0),
            .roundedRect(
                x: 101, y: 68, width: 13, height: 3, radius: 1.5, fill: .color(paleLine), stroke: nil, lineWidth: 0),
        ]
    }
}
