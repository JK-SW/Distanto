import Foundation
import Synchronization
import Testing

@testable import DistantoKit

struct ModuleTrustTests {
    static let path = "/usr/local/lib/example/pkcs11.dylib"
    static let version1 = ModuleTrustChecker.FileIdentity(
        size: 10, modified: timespec(tv_sec: 1, tv_nsec: 0), changed: timespec(tv_sec: 1, tv_nsec: 0), inode: 1,
        device: 1)

    /// Counts the expensive checks, to see what the cache saves.
    final class Calls: Sendable {
        let signature = Atomic(0)
        let digest = Atomic(0)
    }

    static func checker(
        identity: ModuleTrustChecker.FileIdentity? = version1, signature: ModuleSignature, sha256: String? = "aa",
        calls: Calls = Calls()
    ) -> ModuleTrustChecker {
        ModuleTrustChecker(
            identity: { _ in identity },
            signature: { _ in
                calls.signature.add(1, ordering: .relaxed)
                return signature
            },
            digest: { _ in
                calls.digest.add(1, ordering: .relaxed)
                return sha256
            })
    }

    /// The diagnostic information reuses the signature found before loading, never checks again.
    @Test func checkedSignatureIsReused() {
        let calls = Calls()
        var checker = Self.checker(signature: .developerID, calls: calls)
        #expect(checker.checkedSignature(ofModuleAt: Self.path) == nil)
        _ = checker.trust(ofModuleAt: Self.path, approvals: .init())
        #expect(checker.checkedSignature(ofModuleAt: Self.path) == .developerID)
        #expect(calls.signature.load(ordering: .relaxed) == 1)
    }

    @Test func verifiedPublisherIsTrustedWithoutHashing() {
        let calls = Calls()
        var checker = Self.checker(signature: .developerID, calls: calls)
        #expect(checker.trust(ofModuleAt: Self.path, approvals: .init()) == .trusted)
        #expect(calls.digest.load(ordering: .relaxed) == 0)
    }

    /// Installed by the system depends on the folders above the file too: asked each time, and a
    /// folder others may write to now means approval, although the file itself is the same.
    @Test func whatTheSystemInstalledIsCheckedEachTime() {
        let answers = Answers([.installedBySystem, .installedBySystem, .unsigned])
        var checker = ModuleTrustChecker(
            identity: { _ in Self.version1 }, signature: { _ in answers.next() }, digest: { _ in "aa" })
        #expect(checker.trust(ofModuleAt: Self.path, approvals: .init()) == .trusted)
        #expect(checker.trust(ofModuleAt: Self.path, approvals: .init()) == .trusted)
        #expect(checker.trust(ofModuleAt: Self.path, approvals: .init()) == .needsApproval(sha256: "aa"))
        #expect(checker.checkedSignature(ofModuleAt: Self.path) == .unsigned)
    }

    final class Answers: @unchecked Sendable {
        private let lock = NSLock()
        private var left: [ModuleSignature]
        init(_ answers: [ModuleSignature]) { left = answers }
        func next() -> ModuleSignature { lock.withLock { left.isEmpty ? .unsigned : left.removeFirst() } }
    }

    @Test(arguments: [ModuleSignature.unverified, .unsigned])
    func otherModulesNeedApprovalOfThatFile(_ signature: ModuleSignature) {
        var checker = Self.checker(signature: signature, sha256: "aa")
        #expect(checker.trust(ofModuleAt: Self.path, approvals: .init()) == .needsApproval(sha256: "aa"))

        var approvals = ModuleApprovals()
        approvals.approve(path: Self.path, sha256: "aa")
        #expect(checker.trust(ofModuleAt: Self.path, approvals: approvals) == .trusted)

        // The approval belongs to the file at that path: another file or another path is not approved.
        #expect(checker.trust(ofModuleAt: "/tmp/other.dylib", approvals: approvals) == .needsApproval(sha256: "aa"))
        var changed = Self.checker(signature: signature, sha256: "bb")
        #expect(changed.trust(ofModuleAt: Self.path, approvals: approvals) == .needsApproval(sha256: "bb"))
    }

    /// A module changed after it was signed is never loaded, not even when the user would approve it.
    @Test func brokenSignatureCannotBeApproved() {
        var checker = Self.checker(signature: .invalid, sha256: "aa")
        var approvals = ModuleApprovals()
        approvals.approve(path: Self.path, sha256: "aa")
        #expect(checker.trust(ofModuleAt: Self.path, approvals: approvals) == .invalidSignature)
    }

    @Test func unreadableFileIsNeverTrusted() {
        var missing = Self.checker(identity: nil, signature: .developerID)
        #expect(missing.trust(ofModuleAt: Self.path, approvals: .init()) == .unreadable)
        var noDigest = Self.checker(signature: .unsigned, sha256: nil)
        #expect(noDigest.trust(ofModuleAt: Self.path, approvals: .init()) == .unreadable)
    }

    @Test func checksAgainOnlyWhenTheFileChanges() {
        let calls = Calls()
        let identity = Mutex(Self.version1)
        var checker = ModuleTrustChecker(
            identity: { _ in identity.withLock { $0 } },
            signature: { _ in
                calls.signature.add(1, ordering: .relaxed)
                return .unverified
            },
            digest: { _ in
                calls.digest.add(1, ordering: .relaxed)
                return "aa"
            })
        // Where the check is cheap (Linux) it runs each time; the hash only when the file changed.
        let signatureChecks = CodeSignature.checkIsCheap ? 3 : 1
        for _ in 0..<3 { _ = checker.trust(ofModuleAt: Self.path, approvals: .init()) }
        #expect(calls.signature.load(ordering: .relaxed) == signatureChecks)
        #expect(calls.digest.load(ordering: .relaxed) == 1)

        // Rewritten in place with the same size and modification time: the status change time differs.
        identity.withLock { $0.changed.tv_nsec = 5 }
        _ = checker.trust(ofModuleAt: Self.path, approvals: .init())
        #expect(calls.signature.load(ordering: .relaxed) == signatureChecks + 1)
        #expect(calls.digest.load(ordering: .relaxed) == 2)
    }

    @Test func hashesAndIdentifiesRealFiles() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "cg-module-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let path = url.path(percentEncoded: false)
        #expect(
            ModuleTrustChecker.sha256(path) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(ModuleTrustChecker.fileIdentity(path)?.size == 3)
        #expect(ModuleTrustChecker.fileIdentity("/nonexistent/module.dylib") == nil)
        #expect(ModuleTrustChecker.fileIdentity(FileManager.default.temporaryDirectory.path) == nil)  // a folder
        // Not code at all: nothing signed, so it can be approved like any unsigned module.
        #expect(CodeSignature.check(atPath: path) == .unsigned)
    }

    /// A symbolic link is checked as the file it leads to: pointing it elsewhere is noticed.
    @Test func followsSymbolicLinks() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "cg-link-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = directory.appending(path: "first.dylib")
        let second = directory.appending(path: "second.dylib")
        let link = directory.appending(path: "module.dylib")
        try Data("first".utf8).write(to: first)
        try Data("second".utf8).write(to: second)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: first)

        var checker = ModuleTrustChecker(signature: { _ in .unsigned })
        let path = link.path(percentEncoded: false)
        let before = checker.trust(ofModuleAt: path, approvals: .init())
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: second)
        let after = checker.trust(ofModuleAt: path, approvals: .init())
        #expect(before == .needsApproval(sha256: try #require(ModuleTrustChecker.sha256(first.path))))
        #expect(after == .needsApproval(sha256: try #require(ModuleTrustChecker.sha256(second.path))))
    }

    #if canImport(Security)
        /// An ad-hoc signature is intact but says nothing about who made the library; changing the code
        /// afterwards breaks it.
        @Test func adHocAndBrokenSignatures() throws {
            let url = FileManager.default.temporaryDirectory.appending(path: "cg-adhoc-\(UUID().uuidString).dylib")
            defer { try? FileManager.default.removeItem(at: url) }
            // One architecture only, so the byte changed below is inside the signed code whatever the
            // layout of the universal original.
            let architecture = try #require(
                try Self.run("/usr/bin/lipo", ["-archs", "/usr/lib/dyld"]).split(separator: " ").first)
            try Self.run(
                "/usr/bin/lipo",
                ["/usr/lib/dyld", "-thin", String(architecture), "-output", url.path(percentEncoded: false)])
            try Self.run("/usr/bin/codesign", ["-f", "-s", "-", url.path(percentEncoded: false)])
            #expect(CodeSignature.check(atPath: url.path(percentEncoded: false)) == .unverified)

            // A byte in the first third: the code, well before the signature at the end of the file.
            let size = try #require(ModuleTrustChecker.fileIdentity(url.path(percentEncoded: false))?.size)
            let offset = UInt64(size / 3)
            let handle = try FileHandle(forUpdating: url)
            try handle.seek(toOffset: offset)
            let byte = try #require(try handle.read(upToCount: 1)).first ?? 0
            try handle.seek(toOffset: offset)
            try handle.write(contentsOf: Data([byte ^ 0xFF]))
            try handle.close()
            #expect(CodeSignature.check(atPath: url.path(percentEncoded: false)) == .invalid)
        }
    #endif

    /// Runs a tool and returns its output (trimmed).
    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "\(tool) \(arguments) failed")
        return (String(bytes: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    #if !os(Linux)
        /// On a Mac with ProID+ installed: its module is signed with a Developer ID (no approval needed).
        /// (Its Linux package installs the module owned by the first user, so there it needs approval.)
        @Test(.enabled(if: FileManager.default.fileExists(atPath: PKCS11ModuleLocator.knownMiddleware[0].modulePath)))
        func installedProIDModuleHasADeveloperID() {
            #expect(CodeSignature.check(atPath: PKCS11ModuleLocator.knownMiddleware[0].modulePath) == .developerID)
        }
    #endif

    #if os(Linux)
        /// A known card module root owns and only root can change; not a file the user could have
        /// put or changed, and no other library of the system (e.g. the p11-kit proxy).
        @Test func trustsTheKnownModulesTheSystemInstalled() throws {
            #expect(CodeSignature.check(atPath: "/bin/sh", knownModules: ["/bin/sh"]) == .installedBySystem)
            // Exactly the known path: another path to the same file is not.
            #expect(CodeSignature.check(atPath: "/bin/sh", knownModules: ["/usr/bin/sh"]) == .unsigned)
            #expect(CodeSignature.check(atPath: "/bin/sh", knownModules: []) == .unsigned)
            #expect(CodeSignature.check(atPath: "/bin/sh") == .unsigned)  // root's, but no card module
            let directory = FileManager.default.temporaryDirectory.appending(path: "cg-module-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let link = directory.appending(path: "libc.so")
            try FileManager.default.createSymbolicLink(
                atPath: link.path(percentEncoded: false), withDestinationPath: "/bin/sh")
            // A link in the user's folder to a module of the system: the user could point it elsewhere.
            let path = link.path(percentEncoded: false)
            #expect(CodeSignature.check(atPath: path, knownModules: [path]) == .unsigned)
            #expect(
                CodeSignature.check(atPath: "relative/module.so", knownModules: ["relative/module.so"]) == .unsigned)
            #expect(
                CodeSignature.check(atPath: "/nonexistent/module.so", knownModules: ["/nonexistent/module.so"])
                    == .unsigned)
            // A copy the user owns (in a folder others may write to) is no system's module.
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o777], ofItemAtPath: directory.path(percentEncoded: false))
            let copy = directory.appending(path: "copy.so").path(percentEncoded: false)
            try FileManager.default.copyItem(atPath: "/bin/sh", toPath: copy)
            #expect(CodeSignature.check(atPath: copy, knownModules: [copy]) == .unsigned)
        }
    #endif
}

struct ModuleProblemTests {
    let path = "/usr/local/lib/example/pkcs11.dylib"

    @Test func trustedModuleIsUsed() {
        let result = ModuleProblem.evaluate(configured: nil, resolved: path) { _ in .trusted }
        #expect(result.module == path)
        #expect(result.problem == nil)
    }

    /// A module set in the connection that is not there is named, not reported as missing software.
    @Test func missingConfiguredModule() {
        let missing = ModuleProblem.evaluate(configured: "/opt/x.dylib", resolved: nil) { _ in .trusted }
        #expect(missing.module == nil)
        #expect(missing.problem == .configuredMissing(path: "/opt/x.dylib"))
        // Nothing set and nothing installed: no module problem (the card software is missing).
        #expect(ModuleProblem.evaluate(configured: "", resolved: nil) { _ in .trusted }.problem == nil)
        #expect(ModuleProblem.evaluate(configured: nil, resolved: nil) { _ in .trusted }.problem == nil)
    }

    @Test func untrustedModulesAreNotLoaded() {
        let cases: [(ModuleTrust, ModuleProblem)] = [
            (.needsApproval(sha256: "aa"), .needsApproval(path: path, sha256: "aa")),
            (.invalidSignature, .invalidSignature(path: path)),
            (.unreadable, .unreadable(path: path)),
        ]
        for (trust, problem) in cases {
            let result = ModuleProblem.evaluate(configured: path, resolved: path) { _ in trust }
            #expect(result.module == nil)
            #expect(result.problem == problem)
        }
    }
}

/// Approvals come only from what the app saved, never from the command line.
@Suite(.serialized)
struct ModuleApprovalsStorageTests {
    @Test(.usesPreferences) func savedApprovalsAreRead() throws {
        let (defaults, domain) = try TestDefaults.make()
        defer { TestDefaults.remove(domain) }
        var approvals = ModuleApprovals()
        approvals.approve(path: "/opt/x.dylib", sha256: "aa")
        approvals.save(in: defaults)
        #expect(ModuleApprovals(savedIn: defaults, domain: domain) == approvals)
    }

    @Test(.usesPreferences) func commandLineCannotApprove() throws {
        let (defaults, domain) = try TestDefaults.make()
        defer { TestDefaults.remove(domain) }
        let arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain) }
        var injected = arguments
        injected[ModuleApprovals.defaultsKey] = ["/opt/evil.dylib": "aa"]
        defaults.setVolatileDomain(injected, forName: UserDefaults.argumentDomain)

        // A plain lookup would take it ...
        #expect(defaults.dictionary(forKey: ModuleApprovals.defaultsKey) != nil)
        // ... the approvals do not.
        #expect(ModuleApprovals(savedIn: defaults, domain: domain).hashes.isEmpty)
    }
}

extension ModuleTrustTests {
    /// The approval says why in the user's words: on Linux a known card software is asked about only
    /// when its files are not protected, any other is unknown; on macOS it is the publisher.
    @Test func theApprovalSaysWhy() {
        let known = PKCS11ModuleLocator.knownMiddleware[0].modulePath
        #if os(Linux)
            #expect(ModuleProblem.needsApproval(path: known, sha256: "aa").approvalReason == .notProtected)
            #expect(
                ModuleProblem.needsApproval(path: "/opt/card/other.so", sha256: "aa").approvalReason == .unknownSoftware
            )
        #else
            #expect(ModuleProblem.needsApproval(path: known, sha256: "aa").approvalReason == .unverifiedPublisher)
        #endif
        #expect(ModuleProblem.unreadable(path: known).approvalReason == nil)
    }
}
