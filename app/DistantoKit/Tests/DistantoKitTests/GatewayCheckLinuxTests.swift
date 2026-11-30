#if os(Linux)
    import Crypto
    import Foundation
    import SwiftASN1
    import Testing
    import X509

    @testable import DistantoKit

    /// The gateway check through the system's curl (URLSession on Linux) against a real TLS server.
    struct GatewayCheckLinuxTests {
        static let openSSL = "/usr/bin/openssl"

        /// A gateway with a certificate no system authority issued is refused before connecting.
        @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: openSSL)))
        func aSelfSignedGatewayIsUntrusted() async throws {
            let directory = FileManager.default.temporaryDirectory.appending(path: "gateway-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let key = P256.Signing.PrivateKey()
            let name = try DistinguishedName { CommonName("127.0.0.1") }
            let certificate = try Certificate(
                version: .v3, serialNumber: .init(), publicKey: .init(key.publicKey),
                notValidBefore: Date().addingTimeInterval(-3600), notValidAfter: Date().addingTimeInterval(86_400),
                issuer: name, subject: name, signatureAlgorithm: .ecdsaWithSHA256,
                extensions: try Certificate.Extensions {
                    SubjectAlternativeNames([.ipAddress(ASN1OctetString(contentBytes: [127, 0, 0, 1]))])
                }, issuerPrivateKey: .init(key))
            let certificateFile = directory.appending(path: "gateway.pem")
            let keyFile = directory.appending(path: "gateway.key")
            try certificate.serializeAsPEM().pemString.write(to: certificateFile, atomically: true, encoding: .utf8)
            try key.pemRepresentation.write(to: keyFile, atomically: true, encoding: .utf8)

            let port = UInt16.random(in: 20_000...60_000)
            let server = Process()
            server.executableURL = URL(filePath: Self.openSSL)
            server.arguments = [
                "s_server", "-accept", "127.0.0.1:\(port)", "-cert", certificateFile.path, "-key", keyFile.path,
                "-www", "-quiet",
            ]
            server.standardOutput = FileHandle.nullDevice
            server.standardError = FileHandle.nullDevice
            try server.run()
            defer { server.terminate() }
            var listening = false
            for _ in 0..<50 where !listening {
                listening =
                    await GatewayReachability.probeWithSockets(host: "127.0.0.1", port: port, timeout: .seconds(1))
                    == .reachable
                if !listening { try await Task.sleep(for: .milliseconds(100)) }
            }
            try #require(listening, "openssl s_server did not start")

            let url = try #require(URL(string: "https://127.0.0.1:\(port)/"))
            #expect(await GatewayCheckResult.probe(url) == .untrusted)
        }
    }
#endif
