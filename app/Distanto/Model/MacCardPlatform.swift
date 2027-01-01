import AppKit
import CryptoKit
@preconcurrency import CryptoTokenKit
import DistantoKit
import Security

extension CardPlatform {
    /// The cards on macOS: certificates from the keychain items of the tokens (the middleware's token
    /// extension, CryptoTokenKit), insertion and removal from `TKTokenWatcher`, the readers from
    /// `CardReaderWatcher`, waking from NSWorkspace.
    @MainActor static var mac: CardPlatform {
        #if DEBUG
            // `DISTANTO_DEMO_CARD=<holder>` (and `DISTANTO_DEMO_CARD_STATE`): screenshots of the
            // documentation (never in a release).
            let demoCard = DemoCard(environment: ProcessInfo.processInfo.environment)
        #else
            let demoCard: DemoCard? = nil
        #endif
        let logger = AppLogger.unified(category: "card")
        let certificates = SystemCertificates(read: MacCardWatch.readCertificates)
        var platform = CardPlatform(
            readCertificates: { certificates.certificates },
            watch: { report in MacCardWatch(certificates: certificates, logger: logger, report: report) },
            checkExecutable: Bundle.main.executableURL, logger: logger, demoCard: demoCard)
        platform.awaitsCertificates = { !certificates.hasAnswered }
        platform.certificatesFromModule = MacCardWatch.certificates(readThroughModule:)
        platform.systemWithholdsCertificates = { MacCardWatch.systemWithholdsCertificates() }
        platform.canResetCards = true
        return platform
    }
}

/// Reports the system's card events to the monitor while it exists.
@MainActor
private final class MacCardWatch {
    private let watcher = TKTokenWatcher()
    private let readers = CardReaderWatcher()
    private var observers: [any NSObjectProtocol] = []
    private let certificates: SystemCertificates
    private let logger: AppLogger

    init(
        certificates: SystemCertificates, logger: AppLogger,
        report: @escaping @MainActor @Sendable (CardEvent) -> Void
    ) {
        self.certificates = certificates
        self.logger = logger
        certificates.onChange = { report(.tokensChanged) }
        certificates.refresh()
        readers.onChange = { present in report(.cardInSomeReader(present)) }
        readers.onReaderChange = { reader, present in report(.reader(reader, cardIn: present)) }
        // CryptoTokenKit calls its handlers on an XPC queue: they must not be main actor isolated
        // (Swift would trap), so they are explicitly @Sendable and hop to the main actor.
        watcher.setInsertionHandler { @Sendable [weak self] tokenID in
            Task { @MainActor in self?.tokenInserted(tokenID) }
        }
        observers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { @Sendable _ in
                Task { @MainActor in
                    // The cards may have been changed meanwhile: what was known before sleeping must not
                    // be checked and confirmed as the cards now.
                    certificates.refresh(within: .seconds(10)) { report(.wokeUp) }
                }
            })
    }

    private func tokenInserted(_ tokenID: String) {
        logger.info("Token inserted: \(public: tokenID)")
        let (logger, certificates) = (logger, certificates)
        watcher.addRemovalHandler(
            { @Sendable removed in
                Task { @MainActor in
                    logger.info("Token removed: \(public: removed)")
                    certificates.tokenRemoved(removed)
                }
            }, forTokenID: tokenID)
        certificates.refresh()
    }

    /// Blocks until the card's software answers (`SystemCertificates`): never on the main actor.
    nonisolated static func readCertificates() -> [CardCertificate] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecAttrAccessGroup as String: kSecAttrAccessGroupToken,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnRef as String: true,
            kSecReturnAttributes as String: true,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let items = result as? [[String: Any]]
        else { return [] }

        return items.compactMap { item -> CardCertificate? in
            guard let tokenID = item[kSecAttrTokenID as String] as? String,
                let ref = item[kSecValueRef as String],
                CFGetTypeID(ref as CFTypeRef) == SecIdentityGetTypeID()
            else { return nil }
            // swiftlint:disable:next force_cast
            let identity = ref as! SecIdentity
            var certificate: SecCertificate?
            guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate else {
                return nil
            }
            return describe(certificate, tokenID: tokenID)
        }
        .sorted { $0.holderName < $1.holderName }
    }

    /// The system lists identities of a card but does not hand them out (seen with ProID+): asked for
    /// their attributes it gives some, asked for the identities themselves none.
    nonisolated static func systemWithholdsCertificates() -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecAttrAccessGroup as String: kSecAttrAccessGroupToken,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return false }
        return (result as? [Any])?.isEmpty == false && readCertificates().isEmpty
    }

    /// The certificates the check read through the PKCS#11 module: those with a key on the card, and
    /// sign-in certificates whose key is not shown before logging in (a card may hold the chain too).
    nonisolated static func certificates(readThroughModule reading: PKCS11CardReading) -> [CardCertificate] {
        var seen = Set<Data>()
        return reading.certificates.compactMap { found -> CardCertificate? in
            guard seen.insert(found.der).inserted,
                let certificate = SecCertificateCreateWithData(nil, found.der as CFData)
            else { return nil }
            let described = describe(certificate, tokenID: "pkcs11:slot-\(found.slot)")
            return found.hasKey || described.isLogon ? described : nil
        }
        .sorted { $0.holderName < $1.holderName }
    }

    nonisolated private static func describe(_ certificate: SecCertificate, tokenID: String) -> CardCertificate {
        let der = SecCertificateCopyData(certificate) as Data
        let values =
            SecCertificateCopyValues(
                certificate,
                [kSecOIDExtendedKeyUsage, kSecOIDX509V1ValidityNotBefore, kSecOIDX509V1ValidityNotAfter] as CFArray,
                nil) as? [String: Any] ?? [:]
        return CardCertificate(
            tokenID: tokenID, holderName: SecCertificateCopySubjectSummary(certificate) as String? ?? tokenID,
            sha1: Insecure.SHA1.hash(data: der).lowercaseHex, extendedKeyUsages: extendedKeyUsages(in: values),
            notBefore: date(in: values, key: kSecOIDX509V1ValidityNotBefore),
            notAfter: date(in: values, key: kSecOIDX509V1ValidityNotAfter), der: der)
    }

    nonisolated private static func extendedKeyUsages(in values: [String: Any]) -> [Data] {
        guard let eku = values[kSecOIDExtendedKeyUsage as String] as? [String: Any],
            let usages = eku[kSecPropertyKeyValue as String] as? [Data]
        else { return [] }
        return usages
    }

    /// Validity dates are given as seconds since the reference date (CFAbsoluteTime).
    nonisolated private static func date(in values: [String: Any], key: CFString) -> Date? {
        guard let entry = values[key as String] as? [String: Any],
            let seconds = entry[kSecPropertyKeyValue as String] as? NSNumber
        else { return nil }
        return Date(timeIntervalSinceReferenceDate: seconds.doubleValue)
    }
}
