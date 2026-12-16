public import Foundation

/// Linux: whether a newer version was released (macOS has Sparkle).
///
/// Once a day the app downloads `linux-version.txt` (the version number only) from the latest
/// release on GitHub; nothing about the user is sent. The package manager installs updates; the
/// app only tells the user, once per version, that one is out (useful without the package
/// repository, or when the system's updates are not run). The downloads of that file also tell
/// the author roughly how many installations run. Turned off with the setting (`enabledKey`).
public struct NewVersionCheck {
    /// The switch in Settings (on until turned off).
    public static let enabledKey = "CheckForNewVersions"
    static let lastCheckKey = "NewVersionCheck.LastCheck"
    static let availableKey = "NewVersionCheck.Available"
    static let dismissedKey = "NewVersionCheck.Dismissed"
    public static let interval: TimeInterval = 86_400
    /// Published by the release workflow with the Linux packages.
    public static let address = link("https://github.com/JK-SW/Distanto/releases/latest/download/linux-version.txt")
    /// What is new, opened from the notice.
    public static let releasePage = link("https://github.com/JK-SW/Distanto/releases/latest")

    private let defaults: UserDefaults
    /// The running version (`nil`: a build from the sources, which never checks).
    private let current: Version?

    public init(defaults: UserDefaults, currentVersion: String) {
        self.defaults = defaults
        current = Version(currentVersion)
    }

    public var isEnabled: Bool { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }

    /// A check is due: on, a released build, and a day since the last one (or the clock went back).
    public func isDue(at date: Date = Date()) -> Bool {
        guard isEnabled, current != nil else { return false }
        guard let last = defaults.object(forKey: Self.lastCheckKey) as? Date else { return true }
        let elapsed = date.timeIntervalSince(last)
        return elapsed >= Self.interval || elapsed < 0
    }

    /// The downloaded file's text (`nil`: the download failed – tried again at the next due check,
    /// so a failure waits a day too, as a success would).
    public func record(published text: String?, at date: Date = Date()) {
        defaults.set(date, forKey: Self.lastCheckKey)
        guard let text, let published = Version(text) else { return }
        defaults.set(published.description, forKey: Self.availableKey)
    }

    /// The newer version to tell the user about, unless they closed its notice.
    public var newVersion: String? {
        guard isEnabled, let current, let available = defaults.string(forKey: Self.availableKey).flatMap(Version.init),
            available > current, defaults.string(forKey: Self.dismissedKey) != available.description
        else { return nil }
        return available.description
    }

    /// The notice was closed: not shown again for this version (a later one is shown).
    public func dismiss() {
        guard let version = newVersion else { return }
        defaults.set(version, forKey: Self.dismissedKey)
    }

    /// Downloads the published version (a few bytes); `nil` on any failure.
    public static func download(from url: URL = address) async -> String? {
        #if os(Linux)
            let response = await LinuxHTTP.request(url, .download(limit: 64), timeout: .seconds(30))
            guard let data = response.downloaded else { return nil }
        #else
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            request.setValue("Distanto", forHTTPHeaderField: "User-Agent")
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            guard let (data, response) = try? await session.data(for: request),
                (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 64
            else { return nil }
        #endif
        return String(data: data, encoding: .utf8)
    }

    /// A released version: numbers separated by dots (`0.8.1`); anything else is not one.
    struct Version: Comparable, CustomStringConvertible {
        let parts: [Int]

        init?(_ text: String) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
            guard (2...4).contains(parts.count), trimmed.allSatisfy({ $0 == "." || ("0"..."9").contains($0) }),
                parts.allSatisfy({ $0 != nil })
            else { return nil }
            self.parts = parts.compactMap { $0 }
        }

        static func < (lhs: Self, rhs: Self) -> Bool {
            for index in 0..<max(lhs.parts.count, rhs.parts.count) {
                let left = index < lhs.parts.count ? lhs.parts[index] : 0
                let right = index < rhs.parts.count ? rhs.parts[index] : 0
                if left != right { return left < right }
            }
            return false
        }

        static func == (lhs: Self, rhs: Self) -> Bool { !(lhs < rhs) && !(rhs < lhs) }

        var description: String { parts.map(String.init).joined(separator: ".") }
    }

    private static func link(_ address: StaticString) -> URL {
        guard let url = URL(string: "\(address)") else { preconditionFailure("invalid URL \(address)") }
        return url
    }
}
