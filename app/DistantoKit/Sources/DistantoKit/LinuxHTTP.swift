#if os(Linux)
    internal import CCurl
    import Foundation
    import Synchronization

    /// The app's own HTTP requests on Linux, with libcurl directly. `URLSession` there stops the
    /// process when a session that made an HTTPS request is released, with libcurl 8.11 and newer
    /// (`_MultiHandle deallocated with non-zero retain count`, swift-corelibs-foundation #5203); a kept
    /// session would instead reuse connections, and the gateway check would not see the certificate
    /// again. Here every request has a connection of its own.
    enum LinuxHTTP {
        struct Response: Sendable {
            /// curl's result (`CURLE_OK`: an HTTP answer came).
            let code: CURLcode
            let status: Int
            let body: Data

            /// The body of a successful answer.
            var downloaded: Data? { code == CURLE_OK && status == 200 ? body : nil }
        }

        enum Kind: Sendable {
            /// `HEAD`; a redirect is the answer, not followed.
            case check
            /// `GET`, redirects followed, a body of at most `limit` bytes (a larger one fails the request).
            case download(limit: Int)
        }

        /// - Parameter timeout: of the whole request.
        static func request(_ url: URL, _ kind: Kind, timeout: Duration) async -> Response {
            let cancellation = Cancellation()
            return await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    // curl blocks its thread: not one of the concurrency pool's.
                    DispatchQueue.global(qos: .userInitiated).async {
                        continuation.resume(
                            returning: perform(
                                url.absoluteString, kind, timeout: timeout, cancellation: cancellation))
                    }
                }
            } onCancel: {
                cancellation.cancelled.store(true, ordering: .relaxed)
            }
        }

        private final class Cancellation: Sendable {
            let cancelled = Atomic<Bool>(false)
        }

        private static func perform(
            _ url: String, _ kind: Kind, timeout: Duration, cancellation: Cancellation
        ) -> Response {
            var limit = 0
            var head: Int32 = 1
            if case .download(let size) = kind {
                limit = size
                head = 0
            }
            var body = [UInt8](repeating: 0, count: limit)
            var length = 0
            var status = 0
            let code = url.withCString { address in
                var request = distanto_request(
                    url: address, head: head, follow_redirects: head == 0 ? 1 : 0,
                    timeout_ms: max(1, Int(timeout.timeInterval * 1000)),
                    cancelled: { context in
                        guard let context else { return 0 }
                        let cancellation = Unmanaged<Cancellation>.fromOpaque(context).takeUnretainedValue()
                        return cancellation.cancelled.load(ordering: .relaxed) ? 1 : 0
                    },
                    context: Unmanaged.passUnretained(cancellation).toOpaque())
                // The callback reads `cancellation` through an unretained pointer.
                return withExtendedLifetime(cancellation) {
                    body.withUnsafeMutableBufferPointer {
                        distanto_fetch(&request, $0.baseAddress, limit, &length, &status)
                    }
                }
            }
            return Response(code: code, status: status, body: Data(body.prefix(length)))
        }
    }
#endif
