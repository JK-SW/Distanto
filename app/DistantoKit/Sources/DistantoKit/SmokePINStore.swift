#if DEBUG
    import Foundation

    /// Debug builds, smoke test: where the user stored a test token's PIN (`SmokePIN`), read through the
    /// system's own tool so the PIN only goes through a pipe – never a command line, the environment or
    /// a file of the app:
    /// - macOS: the login keychain, `security find-generic-password -s distanto-smoke-pin -a <sha1> -w`
    ///   (the item `security add-generic-password` made trusts that tool: no keychain prompt for each
    ///   new debug build);
    /// - Linux: the GNOME keyring through `secret-tool lookup service distanto-smoke-pin card <sha1>` (on
    ///   the user's own session bus: the test may run in a desktop of its own), else the file
    ///   `~/.config/distanto-smoke/pin-<sha1>` if only its owner can read it.
    public enum SmokePINStore {
        /// What the store says: the PIN, none for this certificate, or it cannot be read (a locked
        /// keychain, no keyring on the bus…) – which storing the PIN again would not mend.
        public enum Lookup: Equatable, Sendable {
            case found(String)
            case notStored
            case unavailable(String)
        }

        /// The stored PIN for the certificate (SHA-1, lowercase), without the line end.
        public static func pin(certificate: String) -> Lookup {
            guard isSHA1(certificate) else { return .notStored }
            #if os(macOS)
                // `security` says 44 for an item it does not find.
                let answer = run(
                    "/usr/bin/security", ["find-generic-password", "-s", SmokeTest.pinService, "-a", certificate, "-w"])
                if answer.status == 44 { return .notStored }
                return lookup(answer, tool: "security")
            #else
                if let tool = secretTool {
                    // Nothing found: status 1 and nothing said; a keyring it cannot reach says why.
                    let found = lookup(
                        run(tool, ["lookup", "service", SmokeTest.pinService, "card", certificate], userBus: true),
                        tool: "secret-tool")
                    switch found {
                    case .found: return found
                    case .notStored: break
                    case .unavailable: return privateFile(certificate: certificate) ?? found
                    }
                }
                return privateFile(certificate: certificate) ?? .notStored
            #endif
        }

        private static func lookup(_ answer: ToolAnswer, tool: String) -> Lookup {
            if answer.status == 0 { return answer.output.map { .found($0) } ?? .notStored }  // empty: none
            if answer.status != 0, answer.errors.isEmpty, tool == "secret-tool" { return .notStored }
            let reason = answer.errors.split(separator: "\n").first.map(String.init) ?? "status \(answer.status)"
            return .unavailable("\(tool): \(reason)")
        }

        /// Forgets the PIN after the card refused it.
        public static func delete(certificate: String) {
            guard isSHA1(certificate) else { return }
            #if os(macOS)
                _ = run(
                    "/usr/bin/security", ["delete-generic-password", "-s", SmokeTest.pinService, "-a", certificate])
            #else
                if let tool = secretTool {
                    _ = run(tool, ["clear", "service", SmokeTest.pinService, "card", certificate], userBus: true)
                }
                try? FileManager.default.removeItem(at: fileURL(certificate: certificate))
            #endif
        }

        /// A SHA-1 fingerprint as the client names it (40 lowercase hex digits): nothing else reaches the tools.
        static func isSHA1(_ text: String) -> Bool {
            text.count == 40 && text.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
        }

        #if !os(macOS)
            private static var secretTool: String? {
                ["/usr/bin/secret-tool", "/usr/local/bin/secret-tool"].first {
                    FileManager.default.isExecutableFile(atPath: $0)
                }
            }

            static func fileURL(certificate: String) -> URL {
                FileManager.default.homeDirectoryForCurrentUser.appending(
                    path: ".config/distanto-smoke/pin-\(certificate)")
            }

            /// Only when the file belongs to this user and nobody else may read or write it.
            private static func privateFile(certificate: String) -> Lookup? {
                privateFile(at: fileURL(certificate: certificate))
            }

            /// `stat` itself (Foundation's attribute types differ between platforms): a regular file of this
            /// user, without any permission for the group or others.
            static func privateFile(at url: URL) -> Lookup? {
                var info = stat()
                guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
                    info.st_mode & 0o077 == 0,
                    let text = try? String(contentsOf: url, encoding: .utf8)
                else { return nil }
                let pin = text.trimmingCharacters(in: .newlines)
                return pin.isEmpty ? nil : .found(pin)
            }
        #endif

        /// The tool's exit status, first output line (`nil` when empty) and what it said on its error output.
        private struct ToolAnswer {
            var status: Int32
            var output: String?
            var errors: String
        }

        /// How long the keychain or keyring tool may take.
        static let toolTimeout: TimeInterval = 15

        @discardableResult
        private static func run(_ tool: String, _ arguments: [String], userBus: Bool = false) -> ToolAnswer {
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = arguments
            var environment = ProcessInfo.processInfo.environment
            #if !os(macOS)
                if userBus { environment["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=/run/user/\(getuid())/bus" }
            #endif
            process.environment = environment
            let output = Pipe()
            let errors = Pipe()
            process.standardOutput = output
            process.standardError = errors
            process.standardInput = FileHandle.nullDevice
            let exited = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in exited.signal() }
            do {
                try process.run()
            } catch {
                return ToolAnswer(status: -1, output: nil, errors: error.localizedDescription)
            }
            // Both pipes at once (a tool that fills one while the other is read would never end), and
            // a time limit: a locked keychain or keyring may wait for an unlock prompt nobody answers.
            let collected = ToolOutput()
            collected.read(output.fileHandleForReading, errors: false)
            collected.read(errors.fileHandleForReading, errors: true)
            if exited.wait(timeout: .now() + toolTimeout) == .timedOut {
                process.terminate()
                _ = exited.wait(timeout: .now() + 2)
                return ToolAnswer(status: -2, output: nil, errors: "timed out after \(Int(toolTimeout)) s")
            }
            _ = collected.done.wait(timeout: .now() + 2)
            let (data, said) = collected.values
            let line =
                String(data: data, encoding: .utf8)?.split(separator: "\n", omittingEmptySubsequences: false)
                .first.map(String.init) ?? ""
            let message = String(data: said, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return ToolAnswer(status: process.terminationStatus, output: line.isEmpty ? nil : line, errors: message)
        }
    }

    /// What a tool wrote to its output and error output, each read on its own thread.
    private final class ToolOutput: @unchecked Sendable {
        let done = DispatchGroup()
        private let lock = NSLock()
        private var output = Data()
        private var errors = Data()

        var values: (Data, Data) { lock.withLock { (output, errors) } }

        func read(_ handle: FileHandle, errors isErrors: Bool) {
            done.enter()
            Thread {
                let data = handle.readDataToEndOfFile()
                self.lock.withLock {
                    if isErrors { self.errors = data } else { self.output = data }
                }
                self.done.leave()
            }.start()
        }
    }
#endif
