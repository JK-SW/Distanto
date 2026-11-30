import Foundation
import Testing

@testable import DistantoKit

struct ConnectionListTests {
    static func profile(_ name: String, _ computer: String = "pc.corp.example") throws -> ConnectionProfile {
        ConnectionProfile(name: name, computer: try HostAddress(parsing: computer))
    }

    @Test func selectsTheFirstUntilChosen() throws {
        let (one, two) = (try Self.profile("a"), try Self.profile("b", "pc2.corp.example"))
        var list = ConnectionList(profiles: [one, two], selectedID: UUID())  // a connection that is gone
        #expect(list.selected == one)
        let chosen = list.select(two.id)
        let again = list.select(two.id)
        #expect(chosen && !again, "again: already chosen")
        #expect(list.selected == two)
        #expect(list.rows.map(\.name) == ["a", "b"])
        #expect(list.rows.map(\.computer) == ["pc.corp.example", "pc2.corp.example"])
        #expect(ConnectionList().selected == nil)
    }

    /// Choosing the connection that is selected only as the first one changes nothing.
    @Test func choosingTheShownOneIsNoChange() throws {
        let (one, two) = (try Self.profile("a"), try Self.profile("b"))
        var list = ConnectionList(profiles: [one, two], selectedID: UUID())
        let first = list.select(one.id)
        #expect(!first && list.selected == one)
        let none = list.select(nil)
        #expect(!none && list.selected == one)
        list = ConnectionList(profiles: [one, two], selectedID: two.id)
        let cleared = list.select(nil)
        #expect(cleared && list.selected == one, "no choice: the first")
    }

    @Test func savedConnectionsAreSelected() throws {
        let (one, two) = (try Self.profile("a"), try Self.profile("b"))
        var list = ConnectionList(profiles: [one])
        list.save(two)
        #expect(list.profiles == [one, two] && list.selected == two, "a new one goes to the end")
        var renamed = one
        renamed.name = "renamed"
        list.save(renamed)
        #expect(list.profiles == [renamed, two] && list.selected == renamed, "an edited one keeps its place")
    }

    @Test func deletingMovesTheSelectionOnlyWhenNeeded() throws {
        let (one, two, three) = (try Self.profile("a"), try Self.profile("b"), try Self.profile("c"))
        var list = ConnectionList(profiles: [one, two, three], selectedID: two.id)
        let another = list.delete(three)
        #expect(!another, "another one")
        let selected = list.delete(two)
        #expect(selected && list.selected == one, "the selected one: the first instead")
        // Selected only as the first one (nothing chosen): its removal changes the selection too.
        list = ConnectionList(profiles: [one, two])
        let first = list.delete(one)
        #expect(first && list.selected == two)
        let last = list.delete(two)
        #expect(last && list.selected == nil)
    }
}

extension AppCatalogTests {
    @Test func connectionTextsAreTranslated() throws {
        let catalog = try Self.catalog()
        let texts =
            [ConnectionList.title, ConnectionList.newConnectionName, ConnectionList.rdpFiles]
            + ConnectionCommand.allCases.map(\.title)
        for text in texts {
            for language in ["cs", "sk"] {
                #expect(catalog.string(text, language: language) != text.key, "\(language): \(text.key)")
            }
        }
        #expect(catalog.string(ConnectionCommand.newConnection.title, language: "cs") == "Nové připojení…")
    }
}
