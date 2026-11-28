import AppKit
import DistantoKit
import OSLog
import SwiftUI

/// Takes over what the app kept under its former name (`RenameMigration`), before anything reads
/// the connections or preferences, and explains the new name once.
@MainActor
enum RenameTakeover {
    private static let logger = Logger(subsystem: "io.github.jk-sw.distanto", category: "rename")

    /// Variable that lets a Debug build take over the former name's files: without it a Debug build
    /// never touches them (it moves them for good and puts the former app in the Trash).
    static let debugVariable = "DISTANTO_TAKEOVER"

    /// Runs at launch, before any window.
    static func run() {
        #if DEBUG
            guard ProcessInfo.processInfo.environment[debugVariable] == "1" else { return }
        #endif
        guard !AppDirectories.usesTestData(), let bundleID = Bundle.main.bundleIdentifier else { return }
        // A copy of the former app that runs (a connection open) still uses its files: Distanto
        // starts only after it quit, so it never starts without the user's connections. The
        // transitional update (no Dock icon) is not waited for: it quits once Distanto launched.
        if formerAppRuns() {
            logger.notice("the former app is running; asking the user to quit it first")
            askToQuitFormerApp()
            exit(0)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let migration = RenameMigration(home: home, name: "Distanto", bundleID: bundleID)
        let report = migration.run(preferences: UserDefaults.standard)
        if report.tookOver {
            let moved = report.moved.joined(separator: ", ")
            logger.notice("took over the former name's files: \(moved, privacy: .public)")
        }
        for aside in report.keptAside {
            logger.notice("kept the former files the new name already had in \(aside, privacy: .public)")
        }
        for removed in report.removed {
            logger.info("removed \(removed, privacy: .public)")
        }
        for problem in report.problems {
            logger.error("\(problem, privacy: .public)")
        }
        let folders = RenameMigration.applicationFolders(home: home)
        for app in RenameMigration.formerApps(besides: Bundle.main.bundleURL, applicationFolders: folders) {
            let path = app.path(percentEncoded: false)
            do {
                try FileManager.default.trashItem(at: app, resultingItemURL: nil)
                logger.notice("moved the former app to the Trash: \(path, privacy: .public)")
            } catch {
                let reason = error.localizedDescription
                logger.error("cannot move \(path, privacy: .public) to the Trash: \(reason, privacy: .public)")
            }
        }
    }

    /// The former app as the user ran it (with its Dock icon), not the transitional update.
    private static func formerAppRuns() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: RenameMigration.formerBundleID)
            .contains { !$0.isTerminated && $0.activationPolicy == .regular }
    }

    private static func askToQuitFormerApp() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
        let alert = NSAlert()
        alert.messageText = String(localized: "Quit CardGate first")
        alert.informativeText = String(
            localized: """
                Distanto is the new name of CardGate and takes over its connections and settings. \
                Quit CardGate (this ends its connection), then open Distanto again.
                """)
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }
}

/// The one-time explanation of the new name (`RenameMigration.noticeKey`).
struct RenameNoticeView: View {
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("CardGate is now Distanto")
                .font(.title2.weight(.semibold))
            Text(
                """
                The name CardGate is already used by another product, so the app has a new name. \
                Your connections and settings were moved over; everything works as before.
                """
            )
            .fixedSize(horizontal: false, vertical: true)
            Text("If you kept CardGate in the Dock, add Distanto there again.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("OK", action: done)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420)
        .accessibilityIdentifier("renameNotice")
    }
}

extension View {
    /// Shows `RenameNoticeView` once after the former name's files were taken over, while
    /// `whenFree` (no other sheet or alert of this view: SwiftUI shows only one and would drop the
    /// other); another one that comes up meanwhile goes first and the notice returns after it.
    func renameNotice(whenFree free: Bool) -> some View {
        modifier(RenameNoticeModifier(free: free))
    }
}

private struct RenameNoticeModifier: ViewModifier {
    let free: Bool
    @AppStorage(RenameMigration.noticeKey) private var pending = false

    func body(content: Content) -> some View {
        // Only the OK button ends the notice: the sheet closing for another presentation must
        // not.
        let shown = Binding(get: { pending && free }, set: { _ in })
        content.sheet(isPresented: shown) {
            RenameNoticeView { pending = false }
        }
    }
}
