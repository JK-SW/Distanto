import DistantoKit
import SwiftUI

/// The colors are system colors, so they follow the dark mode.
extension StatusTone {
    /// The mark in a status badge (`nil`: no badge).
    var symbol: String? {
        switch self {
        case .success: "checkmark"
        case .warning: "exclamationmark"
        case .error: "xmark"
        case .info, .neutral: nil
        }
    }

    var color: Color {
        switch self {
        case .success: .green
        case .warning: .orange
        case .error: .red
        case .info: .accentColor
        case .neutral: .secondary
        }
    }

    /// A tinted background that keeps the text readable in light and dark mode.
    var background: Color {
        self == .neutral ? Color.secondary.opacity(0.12) : color.opacity(0.14)
    }
}

/// Content that fills the window's height (a Spacer pushes the buttons to the bottom) and scrolls
/// when it does not fit. Without the scroll view the wrapped notices would set the window's minimum
/// height, measured at the narrowest width, and push everything out of the window.
struct FillingScrollView<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// A notice with an icon, a title and advice: problems with the card, the gateway or the last attempt.
struct NoticeView<Accessory: View>: View {
    let tone: StatusTone
    /// `nil` with `inProgress`.
    let systemImage: String?
    let title: Text
    var message: Text?
    /// Shows a spinner instead of the icon (something is in progress).
    var inProgress = false
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if inProgress {
                    ProgressView().controlSize(.small)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .foregroundStyle(tone.color)
                }
            }
            .font(.title3)
            .frame(width: 22)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                title
                    .font(.callout.weight(.semibold))
                if let message {
                    message
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                accessory
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .background(tone.background, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }
}

extension NoticeView where Accessory == EmptyView {
    init(tone: StatusTone, systemImage: String?, title: Text, message: Text? = nil, inProgress: Bool = false) {
        self.init(tone: tone, systemImage: systemImage, title: title, message: message, inProgress: inProgress) {
            EmptyView()
        }
    }
}

/// The steps of a connection attempt, the current one with a spinner.
struct ConnectionStepsView: View {
    let current: ConnectionStep

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ConnectionStep.allCases, id: \.self) { step in
                row(step, state: step.state(current: current))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("connectionSteps")
    }

    private func row(_ step: ConnectionStep, state: ConnectionStep.State) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Group {
                switch state {
                case .done:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .inProgress:
                    ProgressView().controlSize(.small)
                case .waiting:
                    Image(systemName: "circle")
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 18)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(shared: step.title)
                    .fontWeight(state == .inProgress ? .semibold : .regular)
                    .foregroundStyle(state == .done ? .secondary : .primary)
                if state == .inProgress, let hint = step.hint {
                    Text(shared: hint)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .opacity(state == .waiting ? 0.55 : 1)
        // The icons are hidden: VoiceOver hears the state.
        .accessibilityElement(children: .combine)
        .accessibilityValue(state.accessibilityValue.map { Text(shared: $0) } ?? Text(verbatim: ""))
    }
}

/// The app's picture: a remote desktop secured with a smart card (drawn, so it stays sharp and
/// follows the dark mode and the system's accent colour).
/// docs/images/logo.svg is a copy for the README: keep it in step when the drawing changes.
struct AppIllustration: View {
    var width: CGFloat = 112
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.self) private var environment

    var body: some View {
        // The system's accent colour (the app sets none of its own), as the buttons next to it.
        let accent = Color.accentColor.resolve(in: environment)
        let layers = Illustration.layers(
            dark: colorScheme == .dark,
            accent: Illustration.Color(red: Double(accent.red), green: Double(accent.green), blue: Double(accent.blue)))
        Canvas { context, size in
            context.scaleBy(x: size.width / Illustration.width, y: size.height / Illustration.height)
            for layer in layers {
                var turned = context
                if layer.rotation != 0 {
                    turned.translateBy(x: layer.pivot.x, y: layer.pivot.y)
                    turned.rotate(by: .degrees(layer.rotation))
                    turned.translateBy(x: -layer.pivot.x, y: -layer.pivot.y)
                }
                for shape in layer.shapes { Self.draw(shape, in: turned) }
            }
        }
        .frame(width: width, height: width * Illustration.height / Illustration.width)
        .accessibilityHidden(true)
    }

    /// One shape of the shared picture (`Illustration`, which Linux draws as SVG).
    private static func draw(_ shape: Illustration.Shape, in context: GraphicsContext) {
        switch shape {
        case .roundedRect(let x, let y, let width, let height, let radius, let fill, let stroke, let lineWidth):
            // Circular corners, as SVG draws them on Linux (SwiftUI's default is continuous).
            let path = Path(
                roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius, style: .circular)
            switch fill {
            case .color(let color):
                context.fill(path, with: .color(Color(color)))
            case .verticalGradient(let top, let bottom, let startY, let endY):
                context.fill(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [Color(top), Color(bottom)]), startPoint: CGPoint(x: x + width / 2, y: startY),
                        endPoint: CGPoint(x: x + width / 2, y: endY)))
            }
            if let stroke { context.stroke(path, with: .color(Color(stroke)), lineWidth: lineWidth) }
        case .lines(let steps, let color, let width, let roundCaps):
            var path = Path()
            for step in steps {
                switch step {
                case .move(let point): path.move(to: CGPoint(x: point.x, y: point.y))
                case .line(let point): path.addLine(to: CGPoint(x: point.x, y: point.y))
                case .arc(let center, let radius, let start, let end, let clockwise):
                    path.addArc(
                        center: CGPoint(x: center.x, y: center.y), radius: radius, startAngle: .degrees(start),
                        endAngle: .degrees(end), clockwise: clockwise)
                }
            }
            context.stroke(
                path, with: .color(Color(color)),
                style: StrokeStyle(lineWidth: width, lineCap: roundCaps ? .round : .butt))
        }
    }
}

extension Color {
    fileprivate init(_ color: Illustration.Color) {
        self.init(red: color.red, green: color.green, blue: color.blue, opacity: color.opacity)
    }
}
