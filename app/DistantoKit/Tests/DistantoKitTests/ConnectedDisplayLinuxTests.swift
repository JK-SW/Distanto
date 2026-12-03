import DistantoKit
import Testing

struct ConnectedDisplayLinuxTests {
    typealias Monitor = ConnectedDisplay.LinuxMonitor

    let laptop = Monitor(
        connector: "eDP-1", manufacturer: "BOE", model: "0x0abc", description: "Built-in display", x: 0, y: 0)
    let dell = Monitor(
        connector: "DP-1", manufacturer: "Dell Inc.", model: "DELL U2720Q", description: "Dell 27\"", x: 1920, y: 0)

    /// The built-in display has its own key (its name changes with the language); another display
    /// is found by its manufacturer and model, and the client by its connector or position.
    @Test func displays() {
        #expect(
            ConnectedDisplay.linux([laptop, dell]) == [
                ConnectedDisplay(
                    name: "Built-in display", id: "0,0,eDP-1", key: ConnectedDisplay.builtInKey,
                    identity: "BOE 0x0abc"),
                ConnectedDisplay(
                    name: "Dell 27\"", id: "1920,0,DP-1", key: "Dell Inc.-DELL U2720Q-0",
                    identity: "Dell Inc. DELL U2720Q"),
            ])
    }

    /// The same display on another port (or moved) is still the chosen one; the built-in display is
    /// found in another language too.
    @Test func chosenDisplayFoundAgain() {
        let chosen = ConnectedDisplay.linux([laptop, dell])
        var moved = dell
        moved.connector = "HDMI-1"
        moved.x = -2560
        var czech = laptop
        czech.description = "Vestavěný displej"
        let now = ConnectedDisplay.linux([czech, moved])
        #expect(ConnectedDisplay.display(for: chosen[1].choice, among: now) == now[1])
        #expect(ConnectedDisplay.display(for: chosen[0].choice, among: now) == now[0])
    }

    /// Identical displays are told apart by their connector; unplugged, the chosen one is not its
    /// twin.
    @Test func identicalDisplays() {
        var right = dell
        right.connector = "DP-2"
        right.x = 4480
        let displays = ConnectedDisplay.linux([dell, right])
        #expect(displays.map(\.name) == ["Dell 27\" (DP-1)", "Dell 27\" (DP-2)"])
        #expect(ConnectedDisplay.display(for: displays[1].choice, among: displays) == displays[1])
        #expect(ConnectedDisplay.display(for: displays[1].choice, among: ConnectedDisplay.linux([dell])) == nil)
    }

    /// Different models the desktop names alike show their model; the chosen one is found after the
    /// cable moves to another port, and after the other one is unplugged.
    @Test func differentModelsNamedAlike() {
        var other = dell
        other.connector = "DP-2"
        other.model = "DELL P2723D"
        other.x = 4480
        let displays = ConnectedDisplay.linux([dell, other])
        #expect(displays.map(\.name) == ["Dell 27\" (DELL U2720Q)", "Dell 27\" (DELL P2723D)"])
        other.connector = "HDMI-1"
        let moved = ConnectedDisplay.linux([dell, other])
        #expect(ConnectedDisplay.display(for: displays[1].choice, among: moved) == moved[1])
        let alone = ConnectedDisplay.linux([other])
        #expect(alone.map(\.name) == ["Dell 27\""])
        #expect(ConnectedDisplay.display(for: displays[1].choice, among: alone) == alone[0])
    }

    /// A description with the connector (Sway: "Dell Inc. DELL U2720Q ABC123 (DP-1)") is only shown:
    /// the display is found on another port.
    @Test func descriptionWithTheConnector() {
        var sway = dell
        sway.description = "Dell Inc. DELL U2720Q ABC123 (DP-1)"
        let chosen = ConnectedDisplay.linux([sway])[0].choice
        sway.connector = "DP-2"
        sway.description = "Dell Inc. DELL U2720Q ABC123 (DP-2)"
        let now = ConnectedDisplay.linux([sway])
        #expect(ConnectedDisplay.display(for: chosen, among: now) == now[0])
    }

    /// GTK on X11 tells the connector as the model and no manufacturer: the choice follows the port.
    @Test func xorgFollowsThePort() {
        let xorg = Monitor(connector: "DP-1", model: "DP-1", x: 0, y: 0)
        let display = ConnectedDisplay.linux([xorg])[0]
        #expect(display == ConnectedDisplay(name: "DP-1", id: "0,0,DP-1", key: "connector-DP-1"))
        let other = Monitor(connector: "HDMI-1", model: "HDMI-1", x: 0, y: 0)
        #expect(ConnectedDisplay.display(for: display.choice, among: ConnectedDisplay.linux([other])) == nil)
    }

    /// Without a description: the manufacturer and model, else the connector (also the key then).
    @Test func namesWithoutDescription() {
        let plain = Monitor(connector: "HDMI-1", manufacturer: "LG", model: " 27GL850 ", x: 0, y: 0)
        let unknown = Monitor(connector: "DP-3", description: " ", x: 0, y: 1080)
        let displays = ConnectedDisplay.linux([plain, unknown])
        #expect(displays.map(\.name) == ["LG 27GL850", "DP-3"])
        #expect(displays.map(\.key) == ["LG-27GL850-0", "connector-DP-3"])
        #expect(ConnectedDisplay.display(for: displays[1].choice, among: displays) == displays[1])
    }

    /// A connector or position key is matched with the identity whatever the port's number
    /// (`connector-DP-0` as `connector-DP-1`).
    @Test func connectorKeysAreNoSerialNumbers() {
        for connector in ["DP-0", "DP-1"] {
            let display = ConnectedDisplay.linux([Monitor(connector: connector, x: 0, y: 0)])[0]
            let renamed = ConnectedDisplay(name: "x", id: display.id, key: display.key, identity: "other")
            #expect(ConnectedDisplay.display(for: display.choice, among: [renamed]) == nil, "\(connector)")
            #expect(ConnectedDisplay.display(for: display.choice, among: [display]) == display, "\(connector)")
        }
    }

    /// A display GTK tells no connector of is offered too (the client finds it by its position).
    @Test func displayWithoutConnector() {
        let anonymous = Monitor(connector: "", x: 1920, y: 0)
        let displays = ConnectedDisplay.linux([laptop, anonymous])
        #expect(displays.count == 2)
        #expect(displays[1] == ConnectedDisplay(name: "1920,0", id: "1920,0,", key: "position-1920,0"))
    }
}
