internal import CAdw
import DistantoKit
import Foundation

/// The app's texts: the same catalog the macOS app compiles (`Localizable.xcstrings`), read at start
/// (`StringCatalog`), in the first of the user's languages it has (`LANGUAGE`, `LC_ALL`, `LANG`, …).
@MainActor
enum Texts {
    static let catalog: StringCatalog = {
        for url in catalogLocations {
            if let catalog = try? StringCatalog(contentsOf: url) { return catalog }
        }
        // Without the file the texts are in English (the keys). A constant that always decodes.
        // swiftlint:disable:next force_unwrapping
        return (try? StringCatalog(data: Data(#"{"sourceLanguage": "en", "strings": {}}"#.utf8)))!
    }()

    static let language: String = {
        var preferred: [String] = []
        if var names = g_get_language_names() {
            while let name = names.pointee {
                preferred.append(String(cString: name))
                names += 1
            }
        }
        return catalog.language(preferring: preferred)
    }()

    /// Dates and numbers next to the texts (`Locale.texts(in:)`).
    static var locale: Locale { .texts(in: language) }

    /// `DISTANTO_CATALOG`, else installed next to the app (`share/distanto`), else (debug builds in
    /// the repository) the source file.
    static var catalogLocations: [URL] {
        var locations: [URL] = []
        if let path = ProcessInfo.processInfo.environment["DISTANTO_CATALOG"] { locations.append(URL(filePath: path)) }
        let executable = URL(filePath: "/proc/self/exe").resolvingSymlinksInPath()
        locations.append(
            executable.deletingLastPathComponent().appending(path: "../share/distanto/Localizable.xcstrings"))
        #if DEBUG
            locations.append(
                URL(filePath: #filePath).deletingLastPathComponent()
                    .appending(path: "../../../Distanto/Resources/Localizable.xcstrings"))
        #endif
        return locations
    }
}

extension LocalizedText {
    /// The text in the app's language.
    @MainActor func translated() -> String {
        Texts.catalog.string(self, language: Texts.language)
    }
}
