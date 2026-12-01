public import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif
#if canImport(Security)
    import Security
#endif
#if os(Linux)
    import CSystem
#endif

/// Whether a PKCS#11 module may be loaded. The module runs inside the RDP client, the PIN dialog and
/// the card check, so it sees the PIN: only a module from a verified publisher (Developer ID; on Linux,
/// where libraries carry no signature, one the system's package manager installed) is loaded without
/// asking. Any other (ad-hoc signed, unsigned, another certificate chain) needs the
/// user's explicit approval, which holds for exactly that file (path and SHA-256). A module whose
/// signature is broken (changed after signing) is never loaded.
public enum ModuleTrust: Equatable, Sendable {
    case trusted
    /// Not from a verified publisher and not approved yet (or the file changed since).
    case needsApproval(sha256: String)
    /// Signed, but changed since: it cannot be approved.
    case invalidSignature
    /// The file cannot be read to check it.
    case unreadable
}

/// The code signature of a module.
public enum ModuleSignature: Equatable, Sendable {
    /// Intact and signed with a Developer ID certificate.
    case developerID
    /// Linux: a known card module (`PKCS11ModuleLocator.knownMiddleware`) owned by root in folders only
    /// root can change, as the system's package manager installs it (`CodeSignature.check`).
    case installedBySystem
    /// Intact, but ad-hoc or another certificate: says nothing about who made it.
    case unverified
    case unsigned
    /// Broken: the file was changed after it was signed.
    case invalid
}

/// Modules the user approved, by path, with the SHA-256 of the approved file.
public struct ModuleApprovals: Equatable, Sendable {
    /// Path → SHA-256 (hex); the form kept in the user defaults.
    public private(set) var hashes: [String: String]

    public init(hashes: [String: String] = [:]) {
        self.hashes = hashes
    }

    public func isApproved(path: String, sha256: String) -> Bool {
        hashes[path] == sha256
    }

    /// Approves the file; a module approved before at the same path is replaced.
    public mutating func approve(path: String, sha256: String) {
        hashes[path] = sha256
    }
}

/// Checks modules and remembers the result for each file until it changes, so switching
/// connections or activating the app does not check the signature or hash the file again.
public struct ModuleTrustChecker: Sendable {
    /// What identifies one version of a file: a replaced or rewritten module is checked again. The
    /// status change time cannot be set back (unlike the modification time), so it covers a file
    /// rewritten in place with the same size and its old modification time restored.
    public struct FileIdentity: Equatable, Sendable {
        public var size: Int64
        public var modified: timespec
        public var changed: timespec
        public var inode: UInt64
        public var device: UInt64

        public init(size: Int64, modified: timespec, changed: timespec, inode: UInt64, device: UInt64) {
            self.size = size
            self.modified = modified
            self.changed = changed
            self.inode = inode
            self.device = device
        }

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.size == rhs.size && lhs.inode == rhs.inode && lhs.device == rhs.device
                && lhs.modified.tv_sec == rhs.modified.tv_sec && lhs.modified.tv_nsec == rhs.modified.tv_nsec
                && lhs.changed.tv_sec == rhs.changed.tv_sec && lhs.changed.tv_nsec == rhs.changed.tv_nsec
        }
    }

    private struct Checked: Sendable {
        var identity: FileIdentity
        var signature: ModuleSignature
        var sha256: String?
    }

    private var checked: [String: Checked] = [:]
    private let identity: @Sendable (String) -> FileIdentity?
    private let signature: @Sendable (String) -> ModuleSignature
    private let digest: @Sendable (String) -> String?

    public init(
        identity: @escaping @Sendable (String) -> FileIdentity? = ModuleTrustChecker.fileIdentity,
        signature: @escaping @Sendable (String) -> ModuleSignature = { CodeSignature.check(atPath: $0) },
        digest: @escaping @Sendable (String) -> String? = ModuleTrustChecker.sha256
    ) {
        self.identity = identity
        self.signature = signature
        self.digest = digest
    }

    /// - Parameter path: the path the module is loaded from; the approval is kept for it. The file it
    ///   leads to (through symbolic links) is what is checked, so a link pointed elsewhere is noticed.
    public mutating func trust(ofModuleAt path: String, approvals: ModuleApprovals) -> ModuleTrust {
        let file = Self.resolved(path)
        guard let current = identity(file) else { return .unreadable }
        var entry: Checked
        if var known = checked[path], known.identity == current {
            // Installed by the system depends on the folders above the file too, which may have
            // changed: asked again where that is cheap (Linux: no reading of the file).
            if known.signature == .installedBySystem || CodeSignature.checkIsCheap {
                known.signature = signature(path)
            }
            entry = known
        } else {
            // The path as it is loaded: the check follows its links itself (on Linux the links matter).
            entry = Checked(identity: current, signature: signature(path))
        }
        defer { checked[path] = entry }
        switch entry.signature {
        case .developerID, .installedBySystem: return .trusted
        case .invalid: return .invalidSignature
        case .unverified, .unsigned: break
        }
        if entry.sha256 == nil { entry.sha256 = digest(file) }
        guard let sha256 = entry.sha256 else { return .unreadable }
        return approvals.isApproved(path: path, sha256: sha256) ? .trusted : .needsApproval(sha256: sha256)
    }

    /// The signature found by `trust(ofModuleAt:approvals:)`, if the file has not changed since.
    public func checkedSignature(ofModuleAt path: String) -> ModuleSignature? {
        guard let entry = checked[path], entry.identity == identity(Self.resolved(path)) else { return nil }
        return entry.signature
    }

    /// The file a path leads to, with symbolic links resolved (the path itself if it cannot be).
    static func resolved(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }

    /// Identity of the file itself (`stat` follows symbolic links).
    @Sendable public static func fileIdentity(_ path: String) -> FileIdentity? {
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        // The C types differ in width and sign between Darwin and glibc.
        return FileIdentity(
            size: Int64(info.st_size), modified: info.modified, changed: info.changed, inode: UInt64(info.st_ino),
            device: UInt64(truncatingIfNeeded: info.st_dev))
    }

    @Sendable public static func sha256(_ path: String) -> String? {
        guard let data = try? Data(contentsOf: URL(filePath: path), options: .mappedIfSafe) else { return nil }
        return SHA256.hash(data: data).lowercaseHex
    }
}

#if canImport(Security)
    /// Code signature checks of libraries loaded into the RDP client (PKCS#11 modules).
    public enum CodeSignature {
        /// It reads and hashes the code: done again only when the file changed.
        static let checkIsCheap = false

        /// Checks the signature for all architectures. An intact signature alone proves nothing (on
        /// Apple silicon all code is signed, at least ad-hoc); only a Developer ID names the publisher.
        /// Only a signature that no longer matches the code or is damaged counts as broken; any other
        /// problem (e.g. an unusual layout the strict check refuses) is treated like an unverified module.
        public static func check(atPath path: String) -> ModuleSignature {
            let path = ModuleTrustChecker.resolved(path)
            var code: SecStaticCode?
            var requirement: SecRequirement?
            guard SecStaticCodeCreateWithPath(URL(filePath: path) as CFURL, [], &code) == errSecSuccess, let code,
                SecRequirementCreateWithString(developerID as CFString, [], &requirement) == errSecSuccess
            else { return .unverified }
            // One validation: the signature first, then the requirement.
            let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
            switch SecStaticCodeCheckValidity(code, flags, requirement) {
            case errSecSuccess: return .developerID
            case errSecCSUnsigned: return .unsigned
            // The code no longer matches its signature, or the signature itself is damaged.
            case errSecCSSignatureFailed, errSecCSSignatureInvalid: return .invalid
            default: return .unverified  // e.g. `errSecCSReqFailed`: intact, but not a Developer ID
            }
        }

        /// Apple's anchor, the Developer ID intermediate and a Developer ID Application leaf.
        static let developerID =
            "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists "
            + "and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    }
#else
    /// Checks of libraries loaded into the RDP client (PKCS#11 modules) where they carry no signature.
    public enum CodeSignature {
        /// Only the owners and permissions of a few folders: done each time the module is used.
        static let checkIsCheap = true

        /// A known card module (ProID+, OpenSC where their packages put them), at exactly that path,
        /// that only an administrator could have put there and only one can change: the folders on
        /// the path (where a link could be pointed elsewhere), the file it leads to and every folder
        /// above that are owned by root and writable by no one else. Any other module needs the
        /// user's approval, like an unsigned one on macOS – also a root-owned loader such as the
        /// p11-kit proxy, which loads further modules the user's files name.
        public static func check(atPath path: String) -> ModuleSignature {
            check(atPath: path, knownModules: PKCS11ModuleLocator.knownMiddleware.map(\.modulePath))
        }

        static func check(atPath path: String, knownModules: [String]) -> ModuleSignature {
            guard path.hasPrefix("/"), knownModules.contains(path),
                onlyRootCanChange((path as NSString).deletingLastPathComponent),
                onlyRootCanChange(ModuleTrustChecker.resolved(path))
            else { return .unsigned }
            return .installedBySystem
        }

        /// The file or folder and every folder above it are root's and writable by no one else, also
        /// through an access control list (an extended one is stored as an attribute; the basic
        /// permissions alone are not).
        private static func onlyRootCanChange(_ path: String) -> Bool {
            var current = path
            while true {
                var info = stat()
                guard stat(current, &info) == 0, info.st_uid == 0, info.st_mode & (S_IWGRP | S_IWOTH) == 0,
                    getxattr(current, "system.posix_acl_access", nil, 0) < 0
                else {
                    return false
                }
                if current == "/" || current.isEmpty { return true }
                current = (current as NSString).deletingLastPathComponent
            }
        }
    }
#endif

/// Why no PKCS#11 module is used although one is set or installed (it is then not loaded).
public enum ModuleProblem: Equatable, Sendable {
    /// The module set in the connection does not exist or cannot be read.
    case configuredMissing(path: String)
    /// Not from a verified publisher; loaded only after the user approves it (`ModuleTrust`).
    case needsApproval(path: String, sha256: String)
    /// Changed after it was signed: never loaded.
    case invalidSignature(path: String)
    case unreadable(path: String)

    /// The module to load and what keeps another one from being used.
    /// - Parameters:
    ///   - configured: the module set in the connection (`nil` or empty: automatic).
    ///   - resolved: what `PKCS11ModuleLocator.resolve` found for it.
    ///   - trust: checks a module (`ModuleTrustChecker.trust`).
    public static func evaluate(
        configured: String?, resolved: String?, trust: (String) -> ModuleTrust
    ) -> (module: String?, problem: ModuleProblem?) {
        let configured = configured.flatMap { $0.isEmpty ? nil : $0 }
        guard let path = resolved else {
            return (nil, configured.map { .configuredMissing(path: $0) })
        }
        switch trust(path) {
        case .trusted: return (path, nil)
        case .needsApproval(let sha256): return (nil, .needsApproval(path: path, sha256: sha256))
        case .invalidSignature: return (nil, .invalidSignature(path: path))
        case .unreadable: return (nil, .unreadable(path: path))
        }
    }
}

extension ModuleProblem {
    /// Why a module needs the user's approval, in words a user understands.
    public enum ApprovalReason: Equatable, Sendable, CaseIterable {
        /// macOS: not signed by a verified developer (Developer ID).
        case unverifiedPublisher
        /// Linux: a known card software whose files can be changed without the administrator's
        /// password (not only root's, `CodeSignature.check`), e.g. installed by a package that left
        /// them to the user who built it.
        case notProtected
        /// Linux: no card software Distanto knows (`PKCS11ModuleLocator.knownMiddleware`).
        case unknownSoftware
    }

    /// For `needsApproval`: on Linux a known module needs it only when its files are not protected.
    public var approvalReason: ApprovalReason? {
        guard case .needsApproval(let path, _) = self else { return nil }
        #if os(Linux)
            return PKCS11ModuleLocator.knownMiddleware.contains { $0.modulePath == path }
                ? .notProtected : .unknownSoftware
        #else
            _ = path
            return .unverifiedPublisher
        #endif
    }
}

extension ModuleApprovals {
    /// Key of the approvals in the app's user defaults.
    public static let defaultsKey = "ApprovedPKCS11Modules"

    /// The approvals the app saved in its own defaults domain. `UserDefaults` lookups would also
    /// take a value from the command line (`-ApprovedPKCS11Modules …`), which must not approve a module.
    public init(savedIn defaults: UserDefaults, domain: String) {
        let saved = defaults.persistentDomain(forName: domain)?[Self.defaultsKey] as? [String: String]
        self.init(hashes: saved ?? [:])
    }

    public func save(in defaults: UserDefaults) {
        defaults.set(hashes, forKey: Self.defaultsKey)
    }
}

extension stat {
    // The time fields have other names in glibc.
    #if canImport(Darwin)
        fileprivate var modified: timespec { st_mtimespec }
        fileprivate var changed: timespec { st_ctimespec }
    #else
        fileprivate var modified: timespec { st_mtim }
        fileprivate var changed: timespec { st_ctim }
    #endif
}
