import DistantoKit
import Foundation
import SwiftUI

extension Text {
    /// A text of the shared code, translated through the app's compiled string catalog into the app's
    /// language (plural forms from the catalog's variations). Labeled: unlabeled, it would take every
    /// `Text("…")` literal from SwiftUI's own initializer. Unlike a literal it is translated when the
    /// view is made, so `.environment(\.locale, …)` and previews in another language do not change it.
    init(shared text: LocalizedText) {
        self.init(verbatim: text.translated())
    }
}

extension Locale {
    /// Dates and numbers in the app's language (`Locale.texts(in:)`).
    static var app: Locale { .texts(in: Bundle.main.preferredLocalizations.first ?? "en") }
}

extension LocalizedText {
    /// The text in the app's language. (Not a `String(localized:)` overload: a string literal would
    /// pick it instead of Foundation's, and Xcode would no longer find the app's own texts.)
    func translated() -> String {
        translated(bundle: .main, language: Bundle.main.preferredLocalizations.first ?? "en")
    }
}

extension Button where Label == Text {
    /// A button titled with a text of the shared code (`ConnectionCommand.title` and the like).
    init(shared title: LocalizedText, action: @escaping @MainActor () -> Void) {
        self.init(action: action) { Text(shared: title) }
    }
}

extension Label where Title == Text, Icon == Image {
    /// A label titled with a text of the shared code (toolbar buttons and the like).
    init(shared title: LocalizedText, systemImage: String) {
        self.init {
            Text(shared: title)
        } icon: {
            Image(systemName: systemImage)
        }
    }
}
