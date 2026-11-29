/// The About window.
public enum AboutDistanto {
    public static let title = AppCommand.about.title

    public static func version(_ version: String) -> LocalizedText { "Version \(version)" }
    public static let summary: LocalizedText = "Remote desktop through an RD Gateway with smart card sign-in."
    public static let authorLine: LocalizedText = "Author: \(ProjectLinks.author)"
    public static let license: LocalizedText = "Licensed under the PolyForm Shield License 1.0.0."
    public static let sourceCode: LocalizedText = "Source Code"
    public static let supportAuthor: LocalizedText = "Support the Author"
    public static let componentLicenses: LocalizedText = "Component Licenses"
    /// Instead of the third-party notices when the file is not in the build.
    public static let licensesMissing: LocalizedText = "The license texts are missing from this build."
    public static let close: LocalizedText = "Close"
}
