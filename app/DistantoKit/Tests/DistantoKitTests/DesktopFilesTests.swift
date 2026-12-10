import Foundation
import Testing

@testable import DistantoKit

/// The Linux menu entry and the software centre's description, from the app's catalog.
struct DesktopFilesTests {
    static func files(release: (version: String, date: String)? = ("1.2.3", "2026-12-01")) throws -> DesktopFiles {
        DesktopFiles(applicationID: "io.example.App", catalog: try AppCatalogTests.catalog(), release: release)
    }

    @Test func theMenuEntryHasTheTranslatedSummary() throws {
        let entry = try Self.files().desktopEntry
        #expect(entry.hasPrefix("[Desktop Entry]\nType=Application\nName=Distanto\n"))
        #expect(entry.contains("\nComment=Remote desktop with smart card sign-in\n"))
        #expect(entry.contains("\nComment[cs]=Vzdálená plocha s přihlášením čipovou kartou\n"))
        #expect(entry.contains("\nComment[sk]="))
        #expect(entry.contains("\nIcon=io.example.App\n") && entry.contains("\nExec=distanto %U\n"))
        #expect(entry.contains("\nMimeType=application/x-rdp;\n"))
        #expect(entry.hasSuffix("\n") && !entry.contains("\n\n"))
    }

    @Test func theDescriptionIsInEveryLanguage() throws {
        let metainfo = try Self.files().metainfo
        #expect(metainfo.contains("<id>io.example.App</id>"))
        #expect(metainfo.contains("<launchable type=\"desktop-id\">io.example.App.desktop</launchable>"))
        #expect(metainfo.contains("<pkgname>distanto</pkgname>"))
        #expect(metainfo.contains("<summary xml:lang=\"cs\">Vzdálená plocha s přihlášením čipovou kartou</summary>"))
        // Each paragraph in English, Czech and Slovak; the apostrophe stays as it is.
        #expect(metainfo.components(separatedBy: "<p>").count == 1 + DesktopFiles.description.count)
        #expect(metainfo.components(separatedBy: "<p xml:lang=").count == 1 + 2 * DesktopFiles.description.count)
        #expect(metainfo.contains("the computer's certificate"))
        #expect(metainfo.contains("<release version=\"1.2.3\" date=\"2026-12-01\"/>"))
        #expect(try !Self.files(release: nil).metainfo.contains("<releases>"))
    }

    @Test func remoteDesktopFilesHaveATypeInEveryLanguage() throws {
        let files = try Self.files()
        #expect(files.mimeTypesName == "io.example.App.xml")
        let types = files.mimeTypes
        #expect(types.contains(#"<mime-type type="application/x-rdp">"#) && types.contains(#"<glob pattern="*.rdp"/>"#))
        #expect(types.contains("<comment>Remote Desktop connection</comment>"))
        #expect(types.contains(#"<comment xml:lang="cs">Připojení ke vzdálené ploše</comment>"#))
        #expect(types.contains(#"<comment xml:lang="sk">"#))
        #expect(files.metainfo.contains("<mediatype>application/x-rdp</mediatype>"))
    }

    @Test func valuesAreEscaped() {
        #expect(DesktopFiles.xml("a < b & \"c\"") == "a &lt; b &amp; &quot;c&quot;")
        #expect(DesktopFiles.entryValue("a\\b\nc") == "a\\\\b\\nc")
    }
}
