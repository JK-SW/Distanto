import Foundation

/// The app's picture (the welcome screen, a connection's overview): a monitor with a lock and a
/// smart card tilted in front of it, in the app's own colours (not the system's accent). Both apps
/// draw it from this description – macOS in a Canvas, Linux as SVG (`svg(dark:)`) – so it looks the same.
public enum Illustration {
    /// The coordinates' extent; the picture keeps this aspect ratio.
    public static let width = 132.0
    public static let height = 104.0

    public struct Color: Equatable, Sendable {
        public let red: Double
        public let green: Double
        public let blue: Double
        public var opacity = 1.0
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
        /// As SwiftUI's `Path.addArc` (degrees, y pointing down, `clockwise` as SwiftUI counts it).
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
    static let lightBlue = Color(red: 0.24, green: 0.53, blue: 0.97)
    static let darkBlue = Color(red: 0.09, green: 0.28, blue: 0.71)
    static let gold = Color(red: 0.91, green: 0.71, blue: 0.29)
    static let goldLine = Color(red: 0.73, green: 0.53, blue: 0.16)
    static let paleLine = Color(red: 0.84, green: 0.86, blue: 0.9)

    public static func layers(dark: Bool) -> [Layer] {
        [Layer(rotation: 0, pivot: Point(x: 0, y: 0), shapes: monitor(dark: dark))]
            // The smart card, slightly tilted in front of the monitor.
            + [Layer(rotation: -8, pivot: Point(x: 104, y: 70), shapes: card(dark: dark))]
    }

    private static func monitor(dark: Bool) -> [Shape] {
        let stand = dark ? Color(red: 0.31, green: 0.5, blue: 0.88) : darkBlue
        return [
            .roundedRect(
                x: 6, y: 6, width: 100, height: 68, radius: 10,
                fill: .verticalGradient(top: lightBlue, bottom: darkBlue, startY: 6, endY: 74), stroke: nil,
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

    // MARK: - SVG

    /// The picture as an SVG document (Linux draws it with the system's SVG loader).
    public static func svg(dark: Bool) -> String {
        var definitions: [String] = []
        var body: [String] = []
        for layer in layers(dark: dark) {
            let shapes = layer.shapes.map { element($0, definitions: &definitions) }
            if layer.rotation == 0 {
                body += shapes
            } else {
                let turn = "rotate(\(number(layer.rotation)) \(number(layer.pivot.x)) \(number(layer.pivot.y)))"
                body.append("<g transform=\"\(turn)\">" + shapes.joined() + "</g>")
            }
        }
        return #"<svg xmlns="http://www.w3.org/2000/svg" width="\#(number(width))" height="\#(number(height))" "#
            + #"viewBox="0 0 \#(number(width)) \#(number(height))">"#
            + (definitions.isEmpty ? "" : "<defs>" + definitions.joined() + "</defs>")
            + body.joined() + "</svg>\n"
    }

    private static func element(_ shape: Shape, definitions: inout [String]) -> String {
        switch shape {
        case .roundedRect(let x, let y, let width, let height, let radius, let fill, let stroke, let lineWidth):
            var attributes = [
                "x": x, "y": y, "width": width, "height": height, "rx": radius,
            ].sorted { $0.key < $1.key }.map { "\($0.key)=\"\(number($0.value))\"" }
            attributes.append(paint(fill, definitions: &definitions))
            if let stroke { attributes.append(strokeAttributes(stroke, width: lineWidth)) }
            return "<rect " + attributes.joined(separator: " ") + "/>"
        case .lines(let steps, let color, let width, let roundCaps):
            var path: [String] = []
            var current = Point(x: 0, y: 0)
            for step in steps {
                switch step {
                case .move(let point):
                    path.append("M\(number(point.x)) \(number(point.y))")
                    current = point
                case .line(let point):
                    path.append("L\(number(point.x)) \(number(point.y))")
                    current = point
                case .arc(let center, let radius, let start, let end, let clockwise):
                    let first = onCircle(center, radius, start)
                    if first != current { path.append("L\(number(first.x)) \(number(first.y))") }
                    // SwiftUI's counterclockwise (y down) is the angles' increasing direction: SVG's sweep 1.
                    let travelled = (clockwise ? start - end : end - start).truncatingRemainder(dividingBy: 360)
                    let large = (travelled < 0 ? travelled + 360 : travelled) > 180 ? 1 : 0
                    current = onCircle(center, radius, end)
                    path.append(
                        "A\(number(radius)) \(number(radius)) 0 \(large) \(clockwise ? 0 : 1) "
                            + "\(number(current.x)) \(number(current.y))")
                }
            }
            return "<path d=\"\(path.joined(separator: " "))\" fill=\"none\" "
                + strokeAttributes(color, width: width) + (roundCaps ? " stroke-linecap=\"round\"" : "") + "/>"
        }
    }

    private static func paint(_ fill: Fill, definitions: inout [String]) -> String {
        switch fill {
        case .color(let color):
            return "fill=\"\(rgb(color))\"" + (color.opacity < 1 ? " fill-opacity=\"\(number(color.opacity))\"" : "")
        case .verticalGradient(let top, let bottom, let startY, let endY):
            let id = "g\(definitions.count)"
            definitions.append(
                "<linearGradient id=\"\(id)\" gradientUnits=\"userSpaceOnUse\" x1=\"0\" y1=\"\(number(startY))\" "
                    + "x2=\"0\" y2=\"\(number(endY))\"><stop offset=\"0\" stop-color=\"\(rgb(top))\"/>"
                    + "<stop offset=\"1\" stop-color=\"\(rgb(bottom))\"/></linearGradient>")
            return "fill=\"url(#\(id))\""
        }
    }

    private static func strokeAttributes(_ color: Color, width: Double) -> String {
        "stroke=\"\(rgb(color))\" stroke-width=\"\(number(width))\""
    }

    private static func onCircle(_ center: Point, _ radius: Double, _ degrees: Double) -> Point {
        let angle = degrees * .pi / 180
        return Point(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }

    private static func rgb(_ color: Color) -> String {
        let parts = [color.red, color.green, color.blue].map { String(Int(($0 * 255).rounded())) }
        return "rgb(" + parts.joined(separator: ",") + ")"
    }

    /// Short and locale-independent (whole numbers without a decimal point, at most 3 decimals).
    static func number(_ value: Double) -> String {
        let rounded = (value * 1000).rounded() / 1000
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        return String(rounded)
    }
}
