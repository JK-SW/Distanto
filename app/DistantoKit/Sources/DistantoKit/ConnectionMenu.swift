public import Foundation

/// The menu a right click opens in the list of connections.
public enum ConnectionMenu {
    /// What a connection's menu offers.
    public enum Command: String, CaseIterable, Sendable {
        case connect, showDesktop, cancel, disconnect
        case edit, duplicate, delete
    }

    public struct Item: Equatable, Sendable {
        public let command: Command
        public let isEnabled: Bool
    }

    /// The items by sections: what the connection does now, then the connection itself. One that
    /// starts, waits or runs must not be edited or deleted; its copy is another connection.
    static func sections(active: Bool, hasDesktop: Bool, stopping: Bool) -> [[Item]] {
        let session: [Item] =
            if hasDesktop {
                [.init(command: .showDesktop, isEnabled: !stopping), .init(command: .disconnect, isEnabled: !stopping)]
            } else if active {
                [.init(command: .cancel, isEnabled: !stopping)]
            } else {
                // Always enabled, as a double click: when it cannot connect, its page says why.
                [.init(command: .connect, isEnabled: true)]
            }
        return [
            session,
            [.init(command: .edit, isEnabled: !active), .init(command: .duplicate, isEnabled: true)],
            [.init(command: .delete, isEnabled: !active)],
        ]
    }

    /// The menu of the empty space below the connections.
    public static let background: [ConnectionCommand] = [.newConnection, .importRDPFile]
}

extension AppModel {
    public func menu(of id: UUID) -> [[ConnectionMenu.Item]] {
        let session = session(of: id)
        return ConnectionMenu.sections(
            active: session?.isActive == true, hasDesktop: session?.hasDesktop == true,
            stopping: session?.isActive == true && session?.controller.isStopping == true)
    }

    /// An item of the connection's menu was chosen. The connection may have changed while the menu was
    /// open (it connected or ended): what no longer applies does nothing.
    public func perform(_ command: ConnectionMenu.Command, on id: UUID) {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        guard menu(of: id).joined().contains(.init(command: command, isEnabled: true)) else { return }
        switch command {
        case .connect, .showDesktop: open(id)
        case .cancel, .disconnect: session(of: id)?.stop()
        case .edit: beginEditing(profile)
        case .duplicate: beginDuplicating(profile)
        case .delete: askingToDelete = profile
        }
    }

    /// Opens the editor with a copy of the saved connection; Save adds it, once something besides the
    /// name differs (`ProfileEditor.sameConnection`).
    public func beginDuplicating(_ profile: ConnectionProfile) {
        var copy = profile
        copy.id = UUID()
        copy.name = connections.nameOfCopy(of: profile)
        editing = ProfileEditor(
            profile: copy, defaultName: copy.name, isNew: true, others: profiles,
            keepSessionActiveAvailable: keepSessionActiveAvailable)
    }

    /// Duplicate in the editor: the connection as it is saved.
    public func duplicateEdited() {
        guard let editor = editing, editor.canDuplicate, let profile = profiles.first(where: { $0.id == editor.id })
        else { return }
        beginDuplicating(profile)
    }

    /// The user confirmed deleting the connection chosen in the menu.
    public func confirmDeletion() {
        guard let profile = askingToDelete else { return }
        askingToDelete = nil
        delete(profile)
    }
}

extension ConnectionList {
    /// "Office 2" for a copy of "Office", or the next free number; a copy of "Office 2" is "Office 3"
    /// when there is an "Office" (else the number belongs to the name, as in "Room 12").
    func nameOfCopy(of profile: ConnectionProfile) -> String {
        let names = Set(profiles.map(\.name))
        var base = profile.name
        if let space = base.lastIndex(of: " "), Int(base[base.index(after: space)...]) != nil,
            names.contains(String(base[..<space]))
        {
            base = String(base[..<space])
        }
        var number = 2
        while names.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }
}

extension ConnectionProfile {
    /// Everything but the name is the same (the usual ports and settings the display mode does not use
    /// make no difference): a second one would only be confusing.
    func hasSameSettings(as other: ConnectionProfile) -> Bool {
        isSameComputer(as: other) && settings(like: other) == other.settings(like: other)
    }

    /// Its settings but the name and the addresses (`isSameComputer` compares those).
    private func settings(like other: ConnectionProfile) -> ConnectionProfile {
        var profile = self
        (profile.id, profile.name) = (other.id, other.name)
        (profile.computer, profile.gateway) = (other.computer, other.gateway)
        profile.display.scale = display.validScale
        if display.mode != .window { profile.display.windowSize = nil }
        // The name may change (the language), but it alone tells identical displays apart.
        if display.mode != .fullScreen {
            profile.display.fullScreenDisplay = nil
        } else if let choice = display.fullScreenDisplay, ConnectedDisplay.hasSerialNumber(choice.key) {
            profile.display.fullScreenDisplay?.name = ""
        }
        return profile
    }
}
