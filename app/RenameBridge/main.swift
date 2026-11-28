import AppKit

// Transitional update for installations of the app under its former name (CardGate).
//
// Sparkle installs an update only with the bundle identifier of the installed app, so the former
// update feed gets this small app with the former identifier. It carries the renamed app (in its
// Resources), puts it next to itself, starts it and quits; the renamed app then takes over the
// former files and moves this app to the Trash (RenameMigration, RenameTakeover).

let renamed = "Distanto.app"
let downloadPage = URL(string: "https://github.com/JK-SW/Distanto/releases/latest")

/// Build number (`CFBundleVersion`) of the app at `url`, nil if there is none.
func build(of url: URL) -> Int? {
    guard let bundle = Bundle(url: url) else { return nil }
    return RenameBridgePlan.build(bundle.object(forInfoDictionaryKey: "CFBundleVersion"))
}

/// What to start: the renamed app as it runs already, or the carried app put next to this one
/// unless the same or a newer build is already there (`RenameBridgePlan`).
enum Start {
    case running(NSRunningApplication)
    case app(URL)
}

@MainActor
func install() throws -> Start {
    guard let carried = Bundle.main.url(forResource: "Distanto", withExtension: "app"),
        let identifier = Bundle(url: carried)?.bundleIdentifier
    else {
        throw CocoaError(.fileNoSuchFile)
    }
    let target = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: renamed)
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        .first { !$0.isTerminated }
    let plan = RenameBridgePlan.decide(
        installedBuild: build(of: target), carriedBuild: build(of: carried) ?? 0, running: running != nil)
    let files = FileManager.default
    switch plan {
    case .useRunning:
        if let running { return .running(running) }
    case .keep:
        break
    case .replace:
        try files.trashItem(at: target, resultingItemURL: nil)
        try files.copyItem(at: carried, to: target)
    case .copy:
        try files.copyItem(at: carried, to: target)
    }
    return .app(target)
}

/// Starts the app at `url` and waits until macOS has launched it.
@MainActor
func launch(_ url: URL) -> Bool {
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var launched = false
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, _ in
        launched = app != nil
        done.signal()
    }
    while done.wait(timeout: .now()) == .timedOut {
        RunLoop.current.run(until: Date.now.addingTimeInterval(0.1))
    }
    return launched
}

/// Explains what to do when the renamed app could not be put in place (no write access, the app
/// runs from a read-only location).
@MainActor
func showFailure() {
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.activate()
    let alert = NSAlert()
    alert.messageText = String(localized: "Distanto could not be installed")
    alert.informativeText = String(
        localized: """
            CardGate is now called Distanto. Download Distanto from the project page and move it to \
            the Applications folder; your connections are taken over at its first start.
            """)
    alert.addButton(withTitle: String(localized: "Open Download Page"))
    alert.addButton(withTitle: String(localized: "Quit"))
    if alert.runModal() == .alertFirstButtonReturn, let downloadPage {
        NSWorkspace.shared.open(downloadPage)
    }
}

switch try? install() {
case .running(let app):
    app.activate()
    exit(0)
case .app(let target) where launch(target):
    exit(0)
default:
    break
}
showFailure()
exit(1)
