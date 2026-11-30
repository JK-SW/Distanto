import CPKCS11
public import Foundation

/// The check of a card on platforms without a system certificate store (Linux): the probe result
/// and the certificates of the present tokens, read through the PKCS#11 module without logging in.
/// Runs in the check process like `PKCS11Probe.probe` (it takes seconds and the driver may hang).
public struct PKCS11CardReading: Equatable, Sendable {
    /// A certificate as stored on the card (DER), the slot of its token (the module's slot ID: stays
    /// while the reader is connected, also when other cards come and go) and whether a key with its
    /// identifier is on the token (some middleware shows none before logging in).
    public struct Certificate: Equatable, Sendable {
        public var der: Data
        public var slot: UInt
        public var hasKey: Bool

        public init(der: Data, slot: UInt, hasKey: Bool) {
            self.der = der
            self.slot = slot
            self.hasKey = hasKey
        }
    }

    /// How long the app waits for a check that reads the certificates: a session on every token
    /// (ProID+ about 10 s for one card), longer than the quick check (`PKCS11ProbeResult.checkTimeout`).
    public static let readTimeout: Duration = .seconds(45)

    public var result: PKCS11ProbeResult
    public var certificates: [Certificate]
    /// A token held more certificates than are read (a safety limit no real card reaches).
    public var certificatesCutOff: Bool

    public init(result: PKCS11ProbeResult, certificates: [Certificate] = [], certificatesCutOff: Bool = false) {
        self.result = result
        let present = result.state == .ready  // only a present card has some
        self.certificates = present ? certificates : []
        self.certificatesCutOff = present && certificatesCutOff
    }

    /// Opens a session on every present token (no login, no PIN) and reads its certificates.
    public static func read(module: String) -> Self {
        final class Found {
            var certificates: [Certificate] = []
        }
        let found = Found()
        var probed = withExtendedLifetime(found) {
            cg_card_probe_reading(
                module,
                { der, length, slot, hasKey, context in
                    guard let der, let context else { return }
                    Unmanaged<Found>.fromOpaque(context).takeUnretainedValue().certificates.append(
                        Certificate(der: Data(bytes: der, count: Int(length)), slot: UInt(slot), hasKey: hasKey != 0))
                },
                Unmanaged.passUnretained(found).toOpaque())
        }
        let state = PKCS11CardState(error: probed.error, tokens: Int(probed.tokens))
        let description = withUnsafeBytes(of: &probed.slot_description) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
        }
        let result = PKCS11ProbeResult(
            state: state, reader: probed.tokens == 1 ? description : nil, info: PKCS11Probe.info(of: probed))
        return PKCS11CardReading(
            result: result, certificates: found.certificates, certificatesCutOff: probed.certificates_cut_off != 0)
    }

    // MARK: - Between the check process and the app

    private static let certificatePrefix = "certificate "
    private static let cutOffLine = "certificates cut off"

    /// The probe result's four lines (`PKCS11ProbeResult.encoded`, always four), then one line per
    /// certificate: `certificate <slot> <key: 1 or 0> <base64 DER>`, and `certificates cut off`.
    public var encoded: String {
        let certificates = certificates.map {
            "\(Self.certificatePrefix)\($0.slot) \($0.hasKey ? 1 : 0) \($0.der.base64EncodedString())"
        }
        return ([result.encoded] + certificates + (certificatesCutOff ? [Self.cutOffLine] : [])).joined(
            separator: "\n")
    }

    public init?(encoded: String) {
        let lines = encoded.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let result = PKCS11ProbeResult(encoded: lines.prefix(4).joined(separator: "\n")) else { return nil }
        var certificates: [Certificate] = []
        var cutOff = false
        for line in lines.dropFirst(4) where !line.isEmpty {
            if line == Self.cutOffLine {
                cutOff = true
                continue
            }
            // Any other line: not the check's output (the card's driver cannot write there, `ReservedOutput`).
            guard line.hasPrefix(Self.certificatePrefix) else { return nil }
            let parts = line.dropFirst(Self.certificatePrefix.count).split(separator: " ")
            guard parts.count == 3, let slot = UInt(parts[0]),
                let key = Int(parts[1]), key == 0 || key == 1, let der = Data(base64Encoded: String(parts[2]))
            else { return nil }
            certificates.append(Certificate(der: der, slot: slot, hasKey: key == 1))
        }
        self.init(result: result, certificates: certificates, certificatesCutOff: cutOff)
    }

    /// What the check process reported (`PKCS11ProbeResult.init(processOutput:signal:)`): a check
    /// that was stopped, crashed or wrote something else has no certificates.
    public init(processOutput: String, signal: Int32?) {
        guard signal == nil else {
            self.init(result: PKCS11ProbeResult(processOutput: "", signal: signal))
            return
        }
        let text = processOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        self =
            Self(encoded: text)
            ?? Self(result: PKCS11ProbeResult(state: .failed(code: PKCS11ProbeResult.unreadableCode)))
    }
}
