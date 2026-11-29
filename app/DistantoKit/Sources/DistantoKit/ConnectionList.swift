public import Foundation

/// The saved connections in their order and which one is selected: the sidebar of both apps.
public struct ConnectionList: Equatable, Sendable {
    public private(set) var profiles: [ConnectionProfile]
    /// As saved; `nil` or a connection that no longer exists selects the first one.
    public private(set) var selectedID: UUID?

    public init(profiles: [ConnectionProfile] = [], selectedID: UUID? = nil) {
        self.profiles = profiles
        self.selectedID = selectedID
    }

    /// The selected connection (the first one when none is chosen).
    public var selected: ConnectionProfile? {
        profiles.first { $0.id == selectedID } ?? profiles.first
    }

    /// One line of the sidebar: the name and, below it, the computer.
    public struct Row: Identifiable, Equatable, Sendable {
        /// The connection the row's actions (edit) work on.
        public let profile: ConnectionProfile
        public var id: UUID { profile.id }
        public var name: String { profile.name }
        public var computer: String { profile.computer.description }
    }

    public var rows: [Row] { profiles.map(Row.init) }

    /// The user picked a connection; `false` when the selected one stays the same (also when it
    /// was selected only as the first one).
    @discardableResult
    public mutating func select(_ id: UUID?) -> Bool {
        let before = selected?.id
        selectedID = id
        return selected?.id != before
    }

    /// A new connection is added at the end, an edited one stays in its place; either is selected.
    public mutating func save(_ profile: ConnectionProfile) {
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        selectedID = profile.id
    }

    /// Removes the connection; `true` when the selected connection changed (the first one is
    /// selected instead), also when it was selected only as the first one.
    @discardableResult
    public mutating func delete(_ profile: ConnectionProfile) -> Bool {
        let before = selected?.id
        profiles.removeAll { $0.id == profile.id }
        if selectedID == profile.id { selectedID = profiles.first?.id }
        return selected?.id != before
    }
}
