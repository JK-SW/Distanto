import Foundation
import Testing

@testable import DistantoKit

struct PKCS11CardReadingTests {
    let reading = PKCS11CardReading(
        result: PKCS11ProbeResult(
            state: .ready, reader: "Example Reader 0",
            info: PKCS11ModuleInfo(module: "Example Corp – Example PKCS#11, 1.0", token: "Example Card")),
        certificates: [
            .init(der: Data([0x30, 0x03, 1, 2, 3]), slot: 0, hasKey: true),
            .init(der: Data([0x30, 0x00]), slot: 3, hasKey: false),
        ])

    @Test func travelsFromTheCheckProcess() {
        #expect(PKCS11CardReading(processOutput: reading.encoded + "\n", signal: nil) == reading)
        // The certificates follow the result's lines, which are always four (also without a reader,
        // module or card).
        #expect(
            PKCS11ProbeResult(state: .noToken).encoded.split(separator: "\n", omittingEmptySubsequences: false).count
                == 4)
        let bare = PKCS11CardReading(result: PKCS11ProbeResult(state: .noToken))
        #expect(PKCS11CardReading(encoded: bare.encoded) == bare)
        let unnamed = PKCS11CardReading(
            result: PKCS11ProbeResult(state: .ready), certificates: [.init(der: Data([1]), slot: 0, hasKey: true)],
            certificatesCutOff: true)
        #expect(PKCS11CardReading(encoded: unnamed.encoded) == unnamed)
    }

    @Test func aBrokenCheckHasNoCertificates() {
        let unreadable = PKCS11ProbeResult(state: .failed(code: PKCS11ProbeResult.unreadableCode))
        #expect(PKCS11CardReading(processOutput: "", signal: nil).result == unreadable)
        // Only the check writes to its output (`ReservedOutput`): any other line, or one cut off, is not its.
        for garbage in ["module says hello", "certif", "certificate x", "certificate 0 2 AA==", "certificate 0 AA=="] {
            #expect(
                PKCS11CardReading(processOutput: reading.encoded + "\n" + garbage, signal: nil).result == unreadable)
        }
        let stopped = PKCS11CardReading(processOutput: reading.encoded, signal: SIGKILL)
        #expect(stopped.result.state == .failed(code: PKCS11ProbeResult.timedOutCode) && stopped.certificates.isEmpty)
        #expect(
            PKCS11CardReading(result: .init(state: .moduleNotLoadable), certificates: reading.certificates)
                .certificates.isEmpty)
    }

    @Test func aMissingModuleIsReported() {
        #expect(PKCS11CardReading.read(module: "/nonexistent/module.so").result.state == .moduleNotLoadable)
    }

    /// The C part: a module compiled from `Fixtures/fake-pkcs11.c` (one token in slot 7: two
    /// certificates with a key, returned one at a time, and a certification authority's without one).
    /// Which of them the app lists is decided in Swift (`cardCertificates`).
    @Test func readsTheCertificatesOfTheTokens() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "pkcs11-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let module = try Self.fakeModule(in: directory)

        let read = PKCS11CardReading.read(module: module.path(percentEncoded: false))
        #expect(read.result.state == .ready && read.result.reader == "Example Reader 0")
        #expect(read.result.info?.token == "Example Corp – Example Card, hardware 0.0, firmware 0.0")
        #expect(
            read.certificates == [
                .init(der: Data([0x30, 0x03, 0x01, 0x02, 0x03]), slot: 7, hasKey: true),  // its public key
                .init(der: Data([0x30, 0x02, 0x04, 0x05]), slot: 7, hasKey: true),  // its private key
                .init(der: Data([0x30, 0x01, 0x09]), slot: 7, hasKey: false),  // the authority's
            ])
        // The quick check (macOS) does not open a session.
        #expect(PKCS11Probe.probe(module: module.path(percentEncoded: false)) == read.result)
    }

    /// A thread of the module may outlive `C_Finalize`: its code must stay loaded, or the check crashes.
    @Test func theModuleStaysLoaded() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "pkcs11-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = try Self.fakeModule(in: directory).path(percentEncoded: false)
        #expect(dlopen(path, RTLD_NOLOAD | RTLD_NOW) == nil)
        _ = PKCS11CardReading.read(module: path)
        #expect(dlopen(path, RTLD_NOLOAD | RTLD_NOW) != nil)
    }

    /// A token that is listed but cannot be read, or not to the end (after the computer slept), is not
    /// one without certificates.
    @Test(arguments: ["SESSION_ERROR=CKR_DEVICE_ERROR", "FIND_ERROR_AT=0", "FIND_ERROR_AT=1"])
    func aTokenThatCannotBeReadIsNoEmptyOne(define: String) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "pkcs11-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let module = try Self.fakeModule(in: directory, defines: ["-D\(define)"])
        let read = PKCS11CardReading.read(module: module.path(percentEncoded: false))
        #expect(read.result.state == .failed(code: 0x30) && read.certificates.isEmpty)
        #expect(PKCS11Probe.probe(module: module.path(percentEncoded: false)).state == .ready)
    }

    /// A card of another issuer: the module lists it but does not know it, inserting it again does not help.
    @Test func aCardTheModuleDoesNotRecognizeIsNoToken() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "pkcs11-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let module = try Self.fakeModule(in: directory, defines: ["-DSESSION_ERROR=CKR_TOKEN_NOT_RECOGNIZED"])
        #expect(PKCS11CardReading.read(module: module.path(percentEncoded: false)).result.state == .noToken)
    }

    private static func fakeModule(in directory: URL, defines: [String] = []) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let tests = URL(filePath: #filePath).deletingLastPathComponent()
        let include = tests.appending(path: "../../Sources/CPKCS11/include").standardized
        let module = directory.appending(path: "fake-pkcs11.so")
        let compiler = Process()
        compiler.executableURL = URL(filePath: "/usr/bin/env")
        compiler.arguments =
            ["cc"] + defines + [
                "-shared", "-fPIC", "-I", include.path(percentEncoded: false), "-o",
                module.path(percentEncoded: false),
                tests.appending(path: "Fixtures/fake-pkcs11.c").path(percentEncoded: false),
            ]
        try compiler.run()
        compiler.waitUntilExit()
        try #require(compiler.terminationStatus == 0)
        return module
    }
}
