/// The notice about a newer version (Linux, `NewVersionCheck`).
public enum NewVersionNotice {
    public static func message(_ version: String) -> LocalizedText { "Distanto \(version) is available." }
    public static let hint: LocalizedText = "It installs with the system's updates (Software Updater, apt or dnf)."
    public static let whatsNew: LocalizedText = "What's New"
    public static let close: LocalizedText = "Close"
}
