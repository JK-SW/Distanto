import Foundation
import Testing

@testable import DistantoKit

@MainActor
struct ProfileEditorTests {
    static func editor(_ profile: ConnectionProfile? = nil, keepSessionActive: Bool = false) -> ProfileEditor {
        ProfileEditor(profile: profile, defaultName: "New", keepSessionActiveAvailable: keepSessionActive)
    }

    @Test func newConnection() {
        let editor = Self.editor()
        #expect(editor.isNew && !editor.isImported && editor.name == "New")
        #expect(editor.computerMessage == .init(text: "Enter the address of your work computer.", isError: false))
        #expect(editor.gatewayMessage == .init(text: "Enter the address of the RD Gateway.", isError: false))
        #expect(editor.moduleMessage == nil && !editor.canSave && editor.makeProfile() == nil)
        #expect(!editor.usesAdvancedSettings)
    }

    @Test func validatesAndMakesTheProfile() throws {
        let editor = Self.editor()
        editor.name = "  Office  "
        editor.computer = "pc 01"
        #expect(editor.computerMessage?.isError == true)
        editor.computer = "pc01.corp.example:99999"
        #expect(editor.computerMessage?.text.key == "The port after the colon must be a number between 1 and 65535.")
        editor.computer = "pc01.corp.example"
        editor.gateway = "rdg.example.com"
        editor.pkcs11Module = "relative/path"
        #expect(editor.moduleMessage?.isError == true && !editor.canSave && editor.usesAdvancedSettings)
        editor.pkcs11Module = " "
        let profile = try #require(editor.makeProfile())
        #expect(profile.name == "Office" && profile.pkcs11Module == nil)
        #expect(
            profile.computer.description == "pc01.corp.example" && profile.gateway?.description == "rdg.example.com")
    }

    @Test func importedConnection() throws {
        var profile = ConnectionProfile(name: "Office", computer: try HostAddress(parsing: "pc01.corp.example"))
        profile.gateway = try HostAddress(parsing: "rdg.example.com")
        let editor = ProfileEditor(importing: profile, keepSessionActiveAvailable: false)
        #expect(editor.isNew && editor.isImported, "warned, and not deleted: it is not saved yet")
        #expect(editor.id == profile.id && editor.name == "Office" && editor.canSave)
    }

    /// The window size is saved only for a window; the chosen display is kept for full screen.
    @Test func windowSizeOnlyForAWindow() throws {
        let editor = Self.editor()
        editor.computer = "pc01.corp.example"
        editor.gateway = "rdg.example.com"
        editor.windowSize = WindowSize(width: 1280, height: 800)
        editor.displayMode = .window
        #expect(try #require(editor.makeProfile()).display.windowSize == WindowSize(width: 1280, height: 800))
        editor.displayMode = .fullScreen
        #expect(try #require(editor.makeProfile()).display.windowSize == nil)
    }

    @Test func whatTheFormShows() throws {
        let editor = Self.editor()
        editor.displayMode = .window
        #expect(editor.showsWindowSize && !editor.showsFullScreenDisplay(connectedDisplays: 2))
        editor.displayMode = .fullScreen
        #expect(!editor.showsWindowSize)
        #expect(
            !editor.showsFullScreenDisplay(connectedDisplays: 1) && editor.showsFullScreenDisplay(connectedDisplays: 2))
        editor.fullScreenDisplay = DisplayChoice(key: "built-in", name: "Built-in")
        #expect(editor.showsFullScreenDisplay(connectedDisplays: 1), "a chosen display that is gone")
        #expect(editor.windowsSignInNote == nil && editor.securityHelp.count == 2)
        editor.windowsSignIn = .password
        #expect(editor.windowsSignInNote != nil && editor.securityHelp.count == 1, "no PIN promise")
        #expect(editor.usesAdvancedSettings)
    }

    @Test func choices() throws {
        let editor = Self.editor()
        #expect(editor.scales == DisplaySettings.scalePresets)
        editor.scale = 110
        #expect(editor.scales.contains(110) && editor.scales == editor.scales.sorted())
        let custom = WindowSize(width: 1000, height: 700)
        editor.windowSize = custom
        let sizes = editor.windowSizes { $0.width <= 1280 }
        #expect(sizes.first == custom && sizes.dropFirst().allSatisfy { $0.width <= 1280 })

        let certificate = CardCertificate(tokenID: "t", holderName: "Jan", sha1: "aa", extendedKeyUsages: [])
        #expect(!editor.chosenCertificateIsMissing(from: [certificate]))
        editor.certificateSHA1 = "bb"
        #expect(editor.chosenCertificateIsMissing(from: [certificate]))
        editor.certificateSHA1 = "aa"
        #expect(!editor.chosenCertificateIsMissing(from: [certificate]))
    }

    @Test func choiceTexts() {
        #expect(ConnectionSecurity.automatic.title(remembered: nil).key == "Automatic")
        #expect(
            ConnectionSecurity.automatic.title(remembered: .nla)
                == LocalizedText(key: "Automatic (%@)", arguments: [.text("NLA")]))
        #expect(ConnectionSecurity.automatic.title(remembered: .rdp).key == "Automatic (RDP Security)")
        let gone = ConnectedDisplay.Option(
            choice: DisplayChoice(key: "k", name: "Dell"), name: "Dell", isConnected: false)
        #expect(ProfileEditor.display(gone) == LocalizedText(key: "%@ (not connected)", arguments: [.text("Dell")]))
        #expect(ProfileEditor.percent(150, locale: Locale(identifier: "en_US")) == "150%")
        #expect(ProfileEditor.automaticWindowSize(locale: Locale(identifier: "en_US")).arguments == [.text("80%")])
    }
}

extension AppCatalogTests {
    /// Every text of the editor, in each state that shows another one.
    @MainActor static var editorTexts: [LocalizedText] {
        let editor = ProfileEditorTests.editor(keepSessionActive: true)
        var texts = ProfileEditor.Section.allCases.flatMap { [$0.title, $0.footer] }
        texts += ProfileEditor.Field.allCases.flatMap { [$0.title, $0.placeholder, $0.help] }
        texts += ProfileEditor.Action.allCases.map(\.title)
        texts += [ProfileEditor.importWarning, ProfileEditor.keepSessionActiveNote, ProfileEditor.deleteQuestion]
        texts += [ProfileEditor.automatic, ProfileEditor.mainDisplay, ProfileEditor.automaticCertificate]
        texts += [ProfileEditor.certificateNotOnCard, ProfileEditor.automaticWindowSize(locale: .texts(in: "en"))]
        texts += DisplaySettings.Mode.allCases.map(\.title) + WindowsSignIn.allCases.map(\.title)
        texts += ConnectionSecurity.allCases.flatMap { security in
            [nil, SecurityMethod.nla, .tls, .rdp].map { security.title(remembered: $0) }
        }
        texts += editor.securityHelp + [editor.computerMessage?.text, editor.gatewayMessage?.text]
        for (computer, module) in [("pc 01", "x"), ("pc:0", "")] {
            editor.computer = computer
            editor.pkcs11Module = module
            texts += [editor.computerMessage?.text, editor.moduleMessage?.text]
        }
        editor.windowsSignIn = .password
        texts.append(editor.windowsSignInNote)
        let option = ConnectedDisplay.Option(
            choice: DisplayChoice(key: "k", name: "Dell"), name: "Dell", isConnected: false)
        let certificate = CardCertificate(
            tokenID: "t", holderName: "Jan", sha1: "aa", extendedKeyUsages: [], notAfter: Date(timeIntervalSince1970: 0)
        )
        texts += [ProfileEditor.display(option), ProfileEditor.certificate(certificate, locale: .texts(in: "en"))]
        return texts.compactMap { $0 }
    }

    /// Translated, except names that stay the same (NLA, the example addresses).
    @MainActor @Test func editorTextsAreTranslated() throws {
        let catalog = try Self.catalog()
        let same: Set = ["NLA", "TLS", "pc01.example.com", "rdg.example.com"]
        for text in Self.editorTexts {
            for language in ["cs", "sk"] {
                let translated = catalog.string(text, language: language)
                #expect(
                    same.contains(text.key) || translated != catalog.string(text, language: "en"),
                    "\(language): \(text.key)")
                // A placeholder left over (the window size's "80 %" is the argument, not one).
                #expect(
                    translated.range(of: "%(@|lld|\\d\\$)", options: .regularExpression) == nil,
                    "\(language): \(text.key)")
            }
        }
        #expect(catalog.string(ProfileEditor.Field.audio.title, language: "cs").hasPrefix("Přehrávat zvuk"))
    }
}
