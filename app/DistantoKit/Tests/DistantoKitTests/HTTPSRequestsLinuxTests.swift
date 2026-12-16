#if os(Linux)
    import Foundation
    import Testing

    @testable import DistantoKit

    /// The address of a local HTTPS server with a certificate the system trusts, set by
    /// `scripts/test-linux-tls.sh`; without it these tests are skipped.
    private let tlsServer = ProcessInfo.processInfo.environment["DISTANTO_TLS_TEST_URL"].flatMap(URL.init(string:))

    /// Every HTTPS request the app makes itself, repeated, with the libcurl of several releases
    /// (`URLSession` stopped the process with libcurl 8.11 and newer, see `LinuxHTTP`). The script also
    /// checks that each gateway check made a connection of its own.
    @Suite(.serialized, .enabled(if: tlsServer != nil))
    struct HTTPSRequestsLinuxTests {
        private static let repeats = 5

        @Test func theNewVersionIsReadThroughARedirect() async throws {
            let url = try #require(tlsServer).appending(path: "redirected")
            for _ in 0..<Self.repeats {
                #expect(await NewVersionCheck.download(from: url) == "1.2.3\n")
            }
        }

        @Test func theGatewayIsTrusted() async throws {
            let url = try #require(tlsServer)
            for _ in 0..<Self.repeats {
                #expect(await GatewayCheckResult.probe(url) == .trusted)
            }
        }

        @Test func theCertificateIsDownloaded() async throws {
            let url = try #require(tlsServer).appending(path: "linux-version.txt")
            for _ in 0..<Self.repeats {
                #expect(await PKINITAnchor.download(url) == Data("1.2.3\n".utf8))
            }
        }

        /// What a long running app keeps open does not grow with the number of requests.
        @Test func openDescriptorsDoNotGrow() async throws {
            let url = try #require(tlsServer)
            func requests(_ times: Int) async {
                for _ in 0..<times {
                    _ = await GatewayCheckResult.probe(url)
                    _ = await NewVersionCheck.download(from: url.appending(path: "linux-version.txt"))
                    _ = await PKINITAnchor.download(url.appending(path: "linux-version.txt"))
                }
            }
            func openDescriptors() throws -> Int {
                try FileManager.default.contentsOfDirectory(atPath: "/proc/self/fd").count
            }
            await requests(Self.repeats)
            let before = try openDescriptors()
            await requests(Self.repeats)
            // The thread pool may open a few at either moment.
            #expect(try openDescriptors() <= before + 3)
        }
    }
#endif
