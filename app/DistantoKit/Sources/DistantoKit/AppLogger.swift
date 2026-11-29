import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

/// A message for the system log (the unified log on macOS, the journal on Linux). Only numbers go in
/// unmarked; anything else says what it is (the compiler asks for it, so an address never ends up
/// in the log by mistake): `\(public: value)` as it is, `\(private: value)` left out,
/// `\(hashed: value)` as a hash that tells whether two messages name the same thing (an address,
/// a file) without naming it.
public struct LogLine: ExpressibleByStringInterpolation, Sendable, Equatable {
    public enum Part: Sendable, Equatable {
        case text(String)
        case hidden
        case hashed(String)
    }

    public private(set) var parts: [Part]

    public init(stringLiteral value: String) {
        parts = [.text(value)]
    }

    public init(stringInterpolation: StringInterpolation) {
        parts = stringInterpolation.parts
    }

    public struct StringInterpolation: StringInterpolationProtocol, Sendable {
        var parts: [Part] = []

        public init(literalCapacity _: Int, interpolationCount _: Int) {}

        public mutating func appendLiteral(_ literal: String) {
            parts.append(.text(literal))
        }

        public mutating func appendInterpolation(_ number: some BinaryInteger) {
            parts.append(.text(String(number)))
        }

        public mutating func appendInterpolation(public value: some Any) {
            parts.append(.text(String(describing: value)))
        }

        public mutating func appendInterpolation(private _: some Any) {
            parts.append(.hidden)
        }

        public mutating func appendInterpolation(hashed value: some Any) {
            parts.append(.hashed(String(describing: value)))
        }
    }

    /// The message without the private values. `salt`: the same within one run of the app, so the
    /// hashes cannot be compared across runs (like `privacy: .private(mask: .hash)` of the unified log).
    public func rendered(salt: String = Self.salt) -> String {
        parts.map { part in
            switch part {
            case .text(let text): text
            case .hidden: "<private>"
            case .hashed(let value):
                "<hash: \(Self.hash(value, salt: salt))>"
            }
        }.joined()
    }

    public static let salt = UUID().uuidString

    private static func hash(_ value: String, salt: String) -> String {
        SHA256.hash(data: Data((salt + value).utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
    }
}

/// Where the shared code logs to; the platform writes the rendered message to the system log.
public struct AppLogger: Sendable {
    public enum Level: Sendable {
        case info, error
    }

    private let write: @Sendable (Level, LogLine) -> Void

    public init(write: @escaping @Sendable (Level, LogLine) -> Void) {
        self.write = write
    }

    public func info(_ message: LogLine) {
        write(.info, message)
    }

    public func error(_ message: LogLine) {
        write(.error, message)
    }

    /// Logs nothing (tests).
    public static let none = AppLogger { _, _ in }
}
