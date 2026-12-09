#if DEBUG
    import Foundation

    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #elseif canImport(Musl)
        import Musl
    #endif

    /// Debug builds, smoke test (`SmokeTest`): whether the PIN dialog may answer with the PIN the user
    /// stored for a test token, and the stored PIN.
    ///
    /// Every wrong PIN counts towards locking the card, so it answers only when all of these hold:
    /// - a test runs with `storedPIN` (`SmokeTest.storedPINVariable` in the environment);
    /// - it has not answered in this test run before (a second request means the first PIN was not
    ///   accepted, or the client asks again: never a second try);
    /// - the client named the certificate (the PIN is stored for that token only: another card in the
    ///   reader, e.g. the user's own, never gets it);
    /// - the card says no wrong PIN was entered since the last correct one, and it is not locked;
    /// - a PIN is stored for that certificate.
    /// The PIN is only returned (written to the client by the dialog); notes say why it was not, never
    /// the PIN.
    public enum SmokePIN {
        public enum Refusal: String, Error, Equatable, Sendable {
            case notAsked = "no stored PIN asked for"
            case askedAgain = "the PIN was asked for again in this run: not answering a second time"
            case noCertificate = "the client named no certificate"
            case unknownCard = "the card's PIN state cannot be read"
            case cardLocked = "the card is locked"
            case attemptsLow = "a wrong PIN was entered since the last correct one: no automatic PIN"
            case notStored = "no PIN is stored for this certificate"
            case storedPINInvalid = "the stored PIN does not have a length this card accepts"
            case storeUnavailable = "the stored PIN cannot be read"
        }

        /// The note when it answered (the runner deletes a refused PIN only after it).
        public static let answeredNote = "answered once with the stored PIN"

        /// The test asks for the stored PIN (any other value of the variable: the normal dialog).
        public static func isAsked(_ environment: [String: String]) -> Bool {
            environment[SmokeTest.storedPINVariable] == "stored"
        }

        /// The PIN to send, or why not.
        /// - Parameters:
        ///   - policy: reads the card's PIN state for the certificate (`PKCS11Probe.pinPolicy`).
        ///   - lookup: the PIN stored for the certificate (SHA-1, lowercase).
        public static func answer(
            environment: [String: String], test: SmokeTest?, policy: (String) -> PINPolicy?,
            lookup: (String) -> SmokePINStore.Lookup
        ) -> Result<String, Refusal> {
            guard let test, test.spec.storedPIN, isAsked(environment) else {
                return .failure(.notAsked)
            }
            var reason: String?
            let result = decide(test: test, environment: environment, policy: policy) { certificate in
                switch lookup(certificate) {
                case .found(let pin): return pin
                case .notStored: return nil
                case .unavailable(let why):
                    reason = why
                    return nil
                }
            }
            let note: String
            switch result {
            case .failure(.notStored) where reason != nil:
                note = "\(Refusal.storeUnavailable.rawValue) (\(reason ?? ""))"
            case .success: note = answeredNote
            case .failure(.notStored):
                // The fingerprint to store the PIN for (not secret: the card shows it to anyone).
                let certificate = environment[FreeRDPCommand.certificateVariable]?.lowercased() ?? "?"
                note = "\(Refusal.notStored.rawValue) (certificate \(certificate))"
            case .failure(let refusal): note = refusal.rawValue
            }
            // Appended: a second request finds the first answer.
            if let handle = try? FileHandle(forWritingTo: test.pinNotesURL) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data((note + "\n").utf8))
                try? handle.close()
            } else {
                try? Data((note + "\n").utf8).write(to: test.pinNotesURL)
            }
            if case .failure(.notStored) = result, reason != nil { return .failure(.storeUnavailable) }
            return result
        }

        private static func decide(
            test: SmokeTest, environment: [String: String], policy: (String) -> PINPolicy?, lookup: (String) -> String?
        ) -> Result<String, Refusal> {
            // Claimed before anything else: two dialogs at once must not both answer.
            let claim = open(test.directory.appending(path: "pin-asked").path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            guard claim >= 0 else { return .failure(.askedAgain) }
            close(claim)
            guard let certificate = environment[FreeRDPCommand.certificateVariable]?.lowercased(), !certificate.isEmpty
            else { return .failure(.noCertificate) }
            guard let state = policy(certificate) else { return .failure(.unknownCard) }
            if state.locked { return .failure(.cardLocked) }
            if state.countLow || state.finalTry { return .failure(.attemptsLow) }
            guard let pin = lookup(certificate), !pin.isEmpty else { return .failure(.notStored) }
            guard state.accepts(pin) else { return .failure(.storedPINInvalid) }
            return .success(pin)
        }
    }
#endif
