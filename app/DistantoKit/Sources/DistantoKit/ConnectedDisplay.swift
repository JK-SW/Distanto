/// The display a profile opens full screen on: found by `key`, the name is shown and tells
/// identical displays apart.
public struct DisplayChoice: Codable, Equatable, Hashable, Sendable {
    /// `built-in`, or vendor, model and serial number (`ConnectedDisplay.key(vendor:model:serial:)`).
    public var key: String
    /// The display's `ConnectedDisplay.identity` when it was chosen (macOS: the name it showed); shown
    /// while it is not connected.
    public var name: String

    public init(key: String, name: String) {
        self.key = key
        self.name = name
    }
}

/// A connected display, as the settings offer it for full screen.
public struct ConnectedDisplay: Equatable, Hashable, Sendable {
    /// The name the system shows (macOS: `NSScreen.localizedName`, in the app's language, identical
    /// models get a number by their order; Linux: `linux(_:)`).
    public var name: String
    /// How the client finds the display while it is connected (`FREERDP_SDL_DISPLAY`, patch 0022):
    /// the CoreGraphics display ID (`NSScreenNumber`) on macOS, `linux(_:)` on Linux.
    public var id: String
    /// Stays the same across restarts, connections and languages (`DisplayChoice.key`).
    public var key: String
    /// Tells it apart from displays with the same key that have no serial number (`DisplayChoice.name`):
    /// the name on macOS, stable properties on Linux (`linux(_:)`; the shown name may change).
    public var identity: String

    public init(name: String, id: String, key: String, identity: String? = nil) {
        self.name = name
        self.id = id
        self.key = key
        self.identity = identity ?? name
    }

    public static let builtInKey = "built-in"

    /// The key of an external display (CGDisplayVendorNumber, ModelNumber, SerialNumber; the serial
    /// number is 0 where the display does not tell it).
    public static func key(vendor: UInt32, model: UInt32, serial: UInt32) -> String {
        "\(vendor)-\(model)-\(serial)"
    }

    public var choice: DisplayChoice { DisplayChoice(key: key, name: identity) }

    /// The connected display a profile chose, or `nil` (the main display) when it is not connected.
    /// The built-in display and one with a serial number are found by their key (their name changes
    /// with the language or the number macOS gives identical models); an external display without a
    /// serial number by its key and identity (otherwise it may be its identical twin).
    public static func display(for choice: DisplayChoice?, among displays: [ConnectedDisplay]) -> ConnectedDisplay? {
        guard let choice else { return nil }
        let same = displays.filter { $0.key == choice.key }
        let named = same.first { $0.identity == choice.name }
        return Self.hasSerialNumber(choice.key) ? named ?? same.first : named
    }

    /// The key tells the display apart from identical models (built in, or with a serial number; a
    /// Linux display's connector or position is no serial number, `linux(_:)`).
    static func hasSerialNumber(_ key: String) -> Bool {
        key == builtInKey
            || !(key.hasSuffix("-0") || key.hasPrefix(linuxConnectorKey) || key.hasPrefix(linuxPositionKey))
    }

    /// What the settings offer besides the main display: the connected displays (the one the profile
    /// chose keeps its choice, so the picker shows it), then the chosen one if it is not connected.
    public static func options(chosen: DisplayChoice?, among displays: [ConnectedDisplay]) -> [Option] {
        let current = display(for: chosen, among: displays)
        var options = displays.map { display in
            Option(choice: display == current ? chosen ?? display.choice : display.choice, name: display.name)
        }
        if let chosen, current == nil {
            options.append(Option(choice: chosen, name: chosen.name, isConnected: false))
        }
        return options
    }

    public struct Option: Equatable, Hashable, Sendable {
        public var choice: DisplayChoice
        /// The name to show: the current one of a connected display.
        public var name: String
        public var isConnected: Bool

        public init(choice: DisplayChoice, name: String, isConnected: Bool = true) {
            self.choice = choice
            self.name = name
            self.isConnected = isConnected
        }
    }
}
