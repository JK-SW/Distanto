import Foundation

extension ConnectedDisplay {
    /// A display as GTK tells it (`GdkMonitor`).
    public struct LinuxMonitor: Equatable, Sendable {
        /// The output it is connected to (`DP-1`, `eDP-1`); empty where GTK does not tell it.
        public var connector: String
        public var manufacturer: String?
        public var model: String?
        /// The name the desktop shows (`Dell 27"`, `Built-in display`).
        public var description: String?
        /// The top left corner in the desktop's units (as the client's SDL counts them: device pixels
        /// in an X11 session, points in a Wayland session).
        public var x: Int
        public var y: Int

        public init(
            connector: String, manufacturer: String? = nil, model: String? = nil, description: String? = nil,
            x: Int, y: Int
        ) {
            self.connector = connector
            self.manufacturer = manufacturer
            self.model = model
            self.description = description
            self.x = x
            self.y = y
        }

        /// A laptop's own display (embedded DisplayPort, LVDS or DSI).
        var isBuiltIn: Bool {
            let connector = connector.lowercased()
            return ["edp", "lvds", "dsi"].contains { connector.hasPrefix($0) }
        }

        fileprivate static func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

        /// The manufacturer, empty if GTK does not tell it.
        var maker: String { manufacturer.map(Self.trim) ?? "" }

        /// The model, empty if GTK does not tell it (GTK on X11 tells the connector as the model).
        var modelName: String {
            let model = model.map(Self.trim) ?? ""
            return model == connector ? "" : model
        }

        /// Manufacturer and model, those GTK tells.
        var product: [String] { [maker, modelName].filter { !$0.isEmpty } }

        /// The connector, else the position (`x,y`).
        var place: String { connector.isEmpty ? "\(x),\(y)" : connector }

        /// What the desktop calls it (only shown: some desktops add the connector or serial number),
        /// else its manufacturer and model, else its connector or position.
        var shownName: String {
            if let description = description.map(Self.trim), !description.isEmpty { return description }
            return product.isEmpty ? place : product.joined(separator: " ")
        }

        /// The built-in display's own key, else the manufacturer and model (no serial number: `-0`),
        /// else the connector or position (Xorg: the port, not the monitor).
        var key: String {
            if isBuiltIn { return ConnectedDisplay.builtInKey }
            if !product.isEmpty { return "\(maker)-\(modelName)-0" }
            return connector.isEmpty
                ? "\(ConnectedDisplay.linuxPositionKey)\(place)" : "\(ConnectedDisplay.linuxConnectorKey)\(place)"
        }

        /// Stable properties only: manufacturer and model, else the connector or position.
        var baseIdentity: String { product.isEmpty ? place : product.joined(separator: " ") }
    }

    static let linuxConnectorKey = "connector-"
    static let linuxPositionKey = "position-"

    /// The displays of a Linux desktop as the settings offer them. GTK tells no serial number: the
    /// built-in display has its own key, another one its manufacturer and model, found by key and
    /// identity (`display(for:among:)`): the manufacturer and model too, for identical displays (same
    /// key) with their connector (the chosen one of them is not found while its twin is unplugged, as
    /// on macOS). The shown name is the desktop's; different models it names alike get their model
    /// (`Dell 27" (DELL U2720Q)`), identical ones their connector. The client finds a display by its
    /// connector (SDL's name for it through XWayland), else by its position (`id` = `x,y,connector`,
    /// patch 0022).
    public static func linux(_ monitors: [LinuxMonitor]) -> [ConnectedDisplay] {
        monitors.map { monitor in
            let twins = monitors.filter { $0.key == monitor.key }.count > 1
            let name = monitor.shownName
            let model = monitor.modelName
            let shown: String
            if twins {
                shown = "\(name) (\(monitor.place))"
            } else if monitors.filter({ $0.shownName == name }).count > 1, !model.isEmpty, !name.contains(model) {
                shown = "\(name) (\(model))"
            } else {
                shown = name
            }
            return ConnectedDisplay(
                name: shown, id: "\(monitor.x),\(monitor.y),\(monitor.connector)", key: monitor.key,
                identity: twins ? "\(monitor.baseIdentity) (\(monitor.place))" : monitor.baseIdentity)
        }
    }
}
