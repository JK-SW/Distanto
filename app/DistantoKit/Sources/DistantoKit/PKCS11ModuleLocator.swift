public import Foundation

/// Finds the PKCS#11 module of an installed smart card middleware.
public struct PKCS11ModuleLocator: Sendable {
    /// A known middleware and where its PKCS#11 module is installed.
    public struct Middleware: Equatable, Sendable {
        public let name: String
        public let modulePath: String
        public let downloadURL: URL?

        public init(name: String, modulePath: String, downloadURL: URL?) {
            self.name = name
            self.modulePath = modulePath
            self.downloadURL = downloadURL
        }
    }

    /// Middleware probed in this order.
    #if os(Linux)
        /// The distributions' packages (Debian and Ubuntu, then Fedora and RHEL), x86_64 only (the
        /// Linux version is amd64 only: ProID+ has no other); the card's module directly, never the
        /// p11-kit proxy (the client loads it in a way only the module itself works).
        public static let knownMiddleware: [Middleware] = [
            .init(
                name: "ProID+", modulePath: "/usr/lib/x86_64-linux-gnu/libproidqcm11.so",
                downloadURL: URL(string: "https://proid.cz")),
            .init(
                name: "ProID+", modulePath: "/usr/lib64/libproidqcm11.so",
                downloadURL: URL(string: "https://proid.cz")),
            .init(
                name: "OpenSC", modulePath: "/usr/lib/x86_64-linux-gnu/opensc-pkcs11.so",
                downloadURL: URL(string: "https://github.com/OpenSC/OpenSC/wiki")),
            .init(
                name: "OpenSC", modulePath: "/usr/lib64/opensc-pkcs11.so",
                downloadURL: URL(string: "https://github.com/OpenSC/OpenSC/wiki")),
            .init(
                name: "OpenSC", modulePath: "/usr/lib64/pkcs11/opensc-pkcs11.so",
                downloadURL: URL(string: "https://github.com/OpenSC/OpenSC/wiki")),
        ]
    #else
        public static let knownMiddleware: [Middleware] = [
            .init(
                name: "ProID+",
                modulePath: "/usr/local/lib/ProIDPlus/libproidqcm11.dylib",
                downloadURL: URL(string: "https://proid.cz")),
            .init(
                name: "OpenSC",
                modulePath: "/Library/OpenSC/lib/opensc-pkcs11.so",
                downloadURL: URL(string: "https://github.com/OpenSC/OpenSC/releases")),
        ]
    #endif

    private let candidates: [Middleware]
    private let isUsable: @Sendable (String) -> Bool

    public init(
        candidates: [Middleware] = Self.knownMiddleware,
        isUsable: @escaping @Sendable (String) -> Bool = { FileManager.default.isReadableFile(atPath: $0) }
    ) {
        self.candidates = candidates
        self.isUsable = isUsable
    }

    /// The module to use: the explicitly configured one if usable, otherwise the first installed one.
    public func resolve(configured: String?) -> String? {
        if let configured, !configured.isEmpty {
            return isUsable(configured) ? configured : nil
        }
        return installed.first?.modulePath
    }

    /// All known middleware that is installed on this computer.
    public var installed: [Middleware] {
        candidates.filter { isUsable($0.modulePath) }
    }
}
