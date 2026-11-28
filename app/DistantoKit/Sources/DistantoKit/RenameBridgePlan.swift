/// What the transitional update (app/RenameBridge, the former app's last update) does with the
/// renamed app it carries. The bridge compiles this file into itself, so it stays free of the rest
/// of DistantoKit.
public enum RenameBridgePlan: Equatable, Sendable {
    /// The renamed app already runs: replacing it would leave the running copy in the Trash, and
    /// opening the new copy would only bring the running one forward. The bridge brings it forward
    /// and quits; the running app updates itself from its own feed.
    case useRunning
    /// Nothing next to the bridge yet: copy the carried app there.
    case copy
    /// The same or a newer build is already there: start it as it is.
    case keep
    /// An older build is there: move it to the Trash and copy the carried app.
    case replace

    /// - Parameters:
    ///   - installedBuild: build number (`CFBundleVersion`) of the renamed app next to the bridge,
    ///     nil when there is none.
    ///   - carriedBuild: build number of the carried app.
    ///   - running: a copy of the renamed app runs (any location).
    public static func decide(installedBuild: Int?, carriedBuild: Int, running: Bool) -> Self {
        if running { return .useRunning }
        guard let installedBuild else { return .copy }
        return installedBuild >= carriedBuild ? .keep : .replace
    }

    /// Build number from an Info.plist value (`CFBundleVersion`); 0 when it is not a number.
    public static func build(_ value: Any?) -> Int {
        Int(value as? String ?? "") ?? 0
    }
}
