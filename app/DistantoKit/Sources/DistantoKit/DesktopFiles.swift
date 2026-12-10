import Foundation

/// The files a Linux package installs so that the desktop knows the app before it runs: the menu
/// entry (`.desktop`, freedesktop.org Desktop Entry) and the software centre's description
/// (AppStream metainfo). Their texts come from the app's catalog in all its languages.
public struct DesktopFiles: Sendable {
    /// The desktop's ID of the Linux app (reverse DNS without the hyphen, which app IDs do not
    /// allow): its D-Bus name and the names of these files and of its icon.
    public static let linuxApplicationID = "io.github.jk_sw.Distanto"

    public let applicationID: String
    public let catalog: StringCatalog
    /// The version and its release date (`YYYY-MM-DD`, from CHANGELOG), when it was released.
    public let release: (version: String, date: String)?

    public init(
        applicationID: String = linuxApplicationID, catalog: StringCatalog, release: (version: String, date: String)?
    ) {
        self.applicationID = applicationID
        self.catalog = catalog
        self.release = release
    }

    /// The name of the .deb and .rpm package that installs the app.
    public static let packageName = "distanto"

    public var iconName: String { "\(applicationID).svg" }

    public var desktopEntryName: String { "\(applicationID).desktop" }
    public var metainfoName: String { "\(applicationID).metainfo.xml" }
    /// In `share/mime/packages`.
    public var mimeTypesName: String { "\(applicationID).xml" }

    /// The type of Remote Desktop files, as Windows App names it on macOS (shared-mime-info does
    /// not know it: the file manager would show them as text and not offer the app).
    public static let rdpMIMEType = "application/x-rdp"

    /// The translations, in a stable order.
    var languages: [String] {
        catalog.languages.subtracting([catalog.sourceLanguage]).sorted()
    }

    /// The menu entry.
    public var desktopEntry: String {
        var lines = ["[Desktop Entry]", "Type=Application", "Name=Distanto"]
        lines.append("Comment=" + Self.entryValue(summary(catalog.sourceLanguage)))
        for language in languages where summary(language) != summary(catalog.sourceLanguage) {
            lines.append("Comment[\(language)]=" + Self.entryValue(summary(language)))
        }
        lines += [
            // Files opened with the app (double-click, Open With) as URIs: one in a network location
            // may have no local path (`AppModel.openRDPFile(notLocalNamed:)`).
            "Exec=distanto %U", "Icon=\(applicationID)", "Terminal=false", "Categories=Network;RemoteAccess;",
            "MimeType=\(Self.rdpMIMEType);", "StartupNotify=true", "SingleMainWindow=true",
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    /// The software centre's description.
    public var metainfo: String {
        var lines = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<component type="desktop-application">"#,
            "  <id>\(applicationID)</id>",
            "  <metadata_license>CC0-1.0</metadata_license>",
            // Not in the SPDX list: named by its own reference (`LicenseRef-proprietary` would show
            // as proprietary in software centres).
            "  <project_license>LicenseRef-PolyForm-Shield-1.0.0</project_license>",
            "  <name>Distanto</name>",
        ]
        lines += translated(element: "summary", indent: "  ") { [summary($0)] }
        lines.append("  <description>")
        lines += translated(element: "p", indent: "    ", description)
        lines += [
            "  </description>",
            #"  <developer id="io.github.jk_sw">"#,
            "    <name>\(Self.xml(ProjectLinks.author))</name>",
            "  </developer>",
            #"  <url type="homepage">\#(ProjectLinks.sourceCode.absoluteString)</url>"#,
            #"  <url type="bugtracker">\#(ProjectLinks.sourceCode.absoluteString)/issues</url>"#,
            #"  <url type="donation">\#(ProjectLinks.donation.absoluteString)</url>"#,
            // The DNF repository's AppStream catalog is this component (scripts/make-linux-repo.sh): GNOME
            // Software matches the package's updates to the app by this name only there, not here.
            "  <pkgname>\(Self.packageName)</pkgname>",
            #"  <launchable type="desktop-id">\#(desktopEntryName)</launchable>"#,
            "  <provides>",
            "    <binary>distanto</binary>",
            "    <mediatype>\(Self.rdpMIMEType)</mediatype>",
            "  </provides>",
            #"  <content_rating type="oars-1.1"/>"#,
        ]
        if let release {
            lines += [
                "  <releases>",
                #"    <release version="\#(Self.xml(release.version))" date="\#(Self.xml(release.date))"/>"#,
                "  </releases>",
            ]
        }
        lines.append("</component>")
        return lines.joined(separator: "\n") + "\n"
    }

    /// The type of `.rdp` files for shared-mime-info (any case of the extension; Remote Desktop
    /// files are UTF-8 or UTF-16 text, so not a kind of `text/plain`).
    public var mimeTypes: String {
        var lines = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">"#,
            #"  <mime-type type="\#(Self.rdpMIMEType)">"#,
        ]
        lines += translated(element: "comment", indent: "    ") { [rdpFileType($0)] }
        lines += [#"    <glob pattern="*.rdp"/>"#, "  </mime-type>", "</mime-info>"]
        return lines.joined(separator: "\n") + "\n"
    }

    /// The texts in the source language, then each translation marked with its language (a text
    /// not translated is left out).
    private func translated(element: String, indent: String, _ texts: (String) -> [String]) -> [String] {
        let source = texts(catalog.sourceLanguage)
        let translations = languages.map { ($0, texts($0)) }
        return source.indices.flatMap { index in
            ["\(indent)<\(element)>\(Self.xml(source[index]))</\(element)>"]
                + translations.compactMap { language, values in
                    guard values[index] != source[index] else { return nil }
                    return #"\#(indent)<\#(element) xml:lang="\#(language)">\#(Self.xml(values[index]))</\#(element)>"#
                }
        }
    }

    static func xml(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
            .replacing("\"", with: "&quot;")
    }

    /// A Desktop Entry value is one line; a backslash starts an escape.
    static func entryValue(_ text: String) -> String {
        text.replacing("\\", with: "\\\\").replacing("\n", with: "\\n").replacing("\t", with: "\\t")
            .replacing("\r", with: "\\r")
    }
}
