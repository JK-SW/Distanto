import Foundation
import Testing

@testable import DistantoKit

struct ConnectionMenuTests {
    private func commands(active: Bool, hasDesktop: Bool = false, stopping: Bool = false) -> [[String]] {
        ConnectionMenu.sections(active: active, hasDesktop: hasDesktop, stopping: stopping).map { section in
            section.map { ($0.isEnabled ? "" : "-") + $0.command.rawValue }
        }
    }

    @Test func offersWhatTheConnectionCanDoNow() {
        #expect(commands(active: false) == [["connect"], ["edit", "duplicate"], ["delete"]])
        #expect(commands(active: true) == [["cancel"], ["-edit", "duplicate"], ["-delete"]])
        #expect(
            commands(active: true, hasDesktop: true)
                == [["showDesktop", "disconnect"], ["-edit", "duplicate"], ["-delete"]])
        #expect(commands(active: true, stopping: true).first == ["-cancel"])
        #expect(commands(active: true, hasDesktop: true, stopping: true).first == ["-showDesktop", "-disconnect"])
    }

    @Test func aCopyGetsTheNextFreeNumber() throws {
        func copy(of name: String, among names: [String]) throws -> String {
            let profiles = try names.map { try ConnectionListTests.profile($0) }
            let profile = try #require(profiles.first { $0.name == name })
            return ConnectionList(profiles: profiles).nameOfCopy(of: profile)
        }
        #expect(try copy(of: "Office", among: ["Office"]) == "Office 2")
        #expect(try copy(of: "Office", among: ["Office", "Office 2", "Office 4"]) == "Office 3")
        #expect(try copy(of: "Office 2", among: ["Office", "Office 2"]) == "Office 3")
        #expect(try copy(of: "Room 12", among: ["Room 12"]) == "Room 12 2", "the number is part of the name")
        #expect(try copy(of: "12", among: ["12"]) == "12 2")
    }
}

struct SameSettingsTests {
    private func profile(_ change: (inout ConnectionProfile) throws -> Void = { _ in }) throws -> ConnectionProfile {
        var profile = ConnectionProfile(
            name: UUID().uuidString, computer: try HostAddress(parsing: "pc01.example.com"),
            gateway: try HostAddress(parsing: "rdg.example.com"))
        try change(&profile)
        return profile
    }

    @Test func onlyTheNameMakesNoDifference() throws {
        let office = try profile()
        #expect(office.hasSameSettings(as: try profile()))
        let others = [
            try profile { $0.computer = try HostAddress(parsing: "pc02.example.com") },
            try profile { $0.gateway = try HostAddress(parsing: "other.example.com") },
            try profile { $0.gateway = nil },
            try profile { $0.pkcs11Module = "/usr/lib/a.so" },
            try profile { $0.certificateSHA1 = "aa" },
            try profile { $0.display.mode = .window },
            try profile { $0.display.scale = 150 },
            try profile { $0.display.fullScreenDisplay = .init(key: "built-in", name: "Built-in") },
            try profile { $0.redirection.clipboard = false },
            try profile { $0.redirection.audio = false },
            try profile { $0.input.scrollLikeThisMac = false },
            try profile { $0.security = .nla },
            try profile { $0.windowsSignIn = .password },
            try profile { $0.keepSessionActive = true },
        ]
        for other in others {
            #expect(!office.hasSameSettings(as: other) && !other.hasSameSettings(as: office), "\(other)")
        }
    }

    @Test func whatHasNoEffectMakesNoDifference() throws {
        let office = try profile()
        #expect(
            office.hasSameSettings(
                as: try profile {
                    $0.computer = try HostAddress(parsing: "PC01.example.com:3389")
                    $0.gateway = try HostAddress(parsing: "rdg.example.com:443")
                    $0.display.windowSize = .init(width: 1280, height: 800)  // full screen
                    $0.display.scale = 7  // not valid: automatic
                }))
        func onDisplay(_ key: String, _ name: String) throws -> ConnectionProfile {
            try profile { $0.display.fullScreenDisplay = .init(key: key, name: name) }
        }
        #expect(
            try onDisplay("built-in", "Built-in").hasSameSettings(as: try onDisplay("built-in", "Vestavěný")))
        #expect(try !onDisplay("4268-1-7", "Dell").hasSameSettings(as: try onDisplay("4268-1-8", "Dell")))
        // Two of the same model without a serial number: only the name tells them apart.
        #expect(try !onDisplay("4268-1-0", "Dell (1)").hasSameSettings(as: try onDisplay("4268-1-0", "Dell (2)")))
        #expect(try onDisplay("4268-1-0", "Dell (1)").hasSameSettings(as: try onDisplay("4268-1-0", "Dell (1)")))
    }
}

extension ProfileEditorTests {
    private static func saved(_ name: String) throws -> ConnectionProfile {
        ConnectionProfile(
            name: name, computer: try HostAddress(parsing: "pc01.example.com"),
            gateway: try HostAddress(parsing: "rdg.example.com"))
    }

    @Test func theSameConnectionIsNotSavedTwice() throws {
        let office = try Self.saved("Office")
        let editor = ProfileEditor(
            profile: nil, defaultName: "New", others: [office], keepSessionActiveAvailable: false)
        editor.computer = "pc01.example.com"
        #expect(editor.sameConnection == nil, "not filled in yet")
        editor.gateway = "rdg.example.com"
        #expect(editor.sameConnection == office && !editor.canSave && editor.makeProfile() == nil)
        #expect(
            editor.sameConnectionMessage
                == "The connection \("Office") has the same settings. Change something besides the name.")
        editor.displayMode = .window
        #expect(editor.sameConnection == nil && editor.sameConnectionMessage == nil && editor.canSave)
        let imported = ProfileEditor(
            importing: try Self.saved("File"), others: [office], keepSessionActiveAvailable: false)
        #expect(imported.sameConnection == office && !imported.canSave)
    }

    /// Two of the same from an older version: they stay, only a change must not make another pair.
    @Test func existingPairsStay() throws {
        let (one, two) = (try Self.saved("a"), try Self.saved("b"))
        var window = try Self.saved("c")
        window.display.mode = .window
        let editor = ProfileEditor(
            profile: one, defaultName: "", others: [one, two, window], keepSessionActiveAvailable: false)
        editor.name = "renamed"
        #expect(editor.canSave)
        editor.displayMode = .window
        #expect(editor.sameConnection == window && !editor.canSave)
    }

    @Test func duplicatesOnlyWhatIsSaved() throws {
        let editor = Self.editor(try Self.saved("Office"))
        #expect(editor.canDuplicate && editor.duplicateHelp == nil)
        editor.audio.toggle()
        #expect(editor.hasChanges && !editor.canDuplicate && editor.duplicateHelp != nil)
        editor.audio.toggle()
        #expect(editor.canDuplicate, "changed back")
        editor.computer = "not valid"
        #expect(!editor.canDuplicate)
        #expect(!Self.editor().canDuplicate, "not saved yet")
    }
}

extension AppModelTests {
    private func addOffice(to model: AppModel) throws -> ConnectionProfile {
        let profile = ConnectionProfile(
            name: "Office", computer: try HostAddress(parsing: "pc01.example.com"),
            gateway: try HostAddress(parsing: "rdg.example.com"))
        model.save(profile)
        return profile
    }

    @Test(.usesPreferences) func duplicatesAConnection() throws {
        defer { cleanUp() }
        let model = model()
        let office = try addOffice(to: model)
        model.perform(.duplicate, on: office.id)
        let editor = try #require(model.editing)
        #expect(editor.isNew && editor.id != office.id && editor.name == "Office 2" && !editor.canSave)
        #expect(model.profiles == [office], "added only by Save")
        editor.displayMode = .window
        model.save(try #require(editor.makeProfile()))
        #expect(model.profiles.map(\.name) == ["Office", "Office 2"] && model.selectedProfile?.id == editor.id)
        // From the editor: the saved connection, in another editor.
        model.perform(.edit, on: office.id)
        let edited = try #require(model.editing)
        edited.name = "Changed"
        model.duplicateEdited()
        #expect(model.editing === edited, "not with changes")
        edited.name = "Office"
        model.duplicateEdited()
        #expect(model.editing !== edited && model.editing?.name == "Office 3" && model.editing?.isNew == true)
    }

    @Test(.usesPreferences) func asksBeforeDeletingFromTheMenu() throws {
        defer { cleanUp() }
        let model = model()
        let office = try addOffice(to: model)
        model.perform(.delete, on: office.id)
        #expect(model.askingToDelete == office && model.isMainWindowInUse && model.profiles == [office])
        model.askingToDelete = nil
        model.confirmDeletion()
        #expect(model.profiles == [office], "not confirmed")
        model.perform(.delete, on: office.id)
        model.confirmDeletion()
        #expect(model.profiles.isEmpty && model.askingToDelete == nil)
    }

    /// The menu was open while the connection started.
    @Test(.usesPreferences) func aRunningConnectionIsOnlyDuplicated() throws {
        defer { cleanUp() }
        let model = model()
        let office = try addOffice(to: model)
        let session = model.makeSession(for: office.id)
        session.preparing = office
        for command in [ConnectionMenu.Command.edit, .delete, .connect, .disconnect] {
            model.perform(command, on: office.id)
        }
        #expect(model.editing == nil && model.askingToDelete == nil && session.isActive)
        model.perform(.duplicate, on: office.id)
        #expect(model.editing?.name == "Office 2")
        model.perform(.cancel, on: office.id)
        #expect(!session.isActive)
    }
}

extension AppCatalogTests {
    @Test func menuTextsAreTranslated() throws {
        let catalog = try Self.catalog()
        for text in ConnectionMenu.Command.allCases.map(\.title) {
            for language in ["cs", "sk"] {
                #expect(catalog.string(text, language: language) != text.key, "\(language): \(text.key)")
            }
        }
        let office = ConnectionProfile(name: "Kancelář", computer: try HostAddress(parsing: "pc01.example.com"))
        #expect(catalog.string(ProfileEditor.deleteQuestion(office), language: "cs") == "Smazat připojení Kancelář?")
    }
}
