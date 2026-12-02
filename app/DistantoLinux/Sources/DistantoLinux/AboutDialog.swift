internal import CAdw
import DistantoKit
import Foundation

/// About Distanto, as the macOS app's window (`AboutDistanto`) in libadwaita's dialog: the version,
/// the author, the source code, support for the author, the license and the components' licenses.
@MainActor
enum AboutDialog {
    /// The open one: another is not opened over it (Ctrl+, again, the menu again).
    private static var isOpen = false

    static func present(over window: Widget?) {
        guard !isOpen else { return }
        let executable = URL(filePath: "/proc/self/exe").resolvingSymlinksInPath()
        let dialog = adw_about_dialog_new()
        let about: OpaquePointer? = cast(dialog)
        adw_about_dialog_set_application_name(about, "Distanto")
        adw_about_dialog_set_application_icon(about, LinuxPaths.applicationID)
        adw_about_dialog_set_version(about, LinuxPaths.version(executable: executable))
        adw_about_dialog_set_developer_name(about, ProjectLinks.author)
        adw_about_dialog_set_comments(about, AboutDistanto.summary.translated())
        adw_about_dialog_set_website(about, ProjectLinks.sourceCode.absoluteString)
        adw_about_dialog_set_issue_url(about, ProjectLinks.sourceCode.appending(path: "issues").absoluteString)
        adw_about_dialog_add_link(about, AboutDistanto.supportAuthor.translated(), ProjectLinks.donation.absoluteString)
        adw_about_dialog_set_license_type(about, GTK_LICENSE_CUSTOM)
        adw_about_dialog_set_license(about, AboutDistanto.license.translated())
        if let notices = noticesFile(executable: executable) {
            // Long and plain text: opened in the text editor rather than shown in the dialog.
            adw_about_dialog_add_link(about, AboutDistanto.componentLicenses.translated(), notices.absoluteString)
        }
        isOpen = true
        on(dialog, "closed") { isOpen = false }
        adw_dialog_present(dialog, window)
    }

    /// The third-party notices the package installs (`scripts/stage-linux.sh`); none in a build
    /// from the sources.
    static func noticesFile(executable: URL) -> URL? {
        let file = executable.deletingLastPathComponent()
            .appending(path: "../share/doc/distanto/ThirdPartyNotices.txt").standardized
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }
}
