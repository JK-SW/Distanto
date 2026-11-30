#if os(Linux)
    import Crypto
    public import Foundation
    import SwiftASN1
    import X509

    extension PKCS11CardReading {
        /// The certificates to sign in with or choose from: those with a key on the card, and those
        /// whose key is not shown before logging in, unless they are a certification authority's (a
        /// card may hold the chain). Each certificate once, also when two tokens hold it. Logs what
        /// cannot be read (the reason, never the certificate).
        public func cardCertificates(logger: AppLogger) -> [CardCertificate] {
            if certificatesCutOff { logger.error("A token holds more certificates than are read") }
            var seen = Set<Data>()
            return certificates.compactMap { found -> CardCertificate? in
                guard seen.insert(found.der).inserted else { return nil }
                let certificate: X509.Certificate
                do {
                    certificate = try X509.Certificate(derEncoded: Array(found.der))
                } catch {
                    logger.error("A certificate in slot \(found.slot) cannot be read: \(public: "\(error)")")
                    return nil
                }
                if !found.hasKey, Self.isAuthority(certificate) { return nil }
                return CardCertificate(certificate, der: found.der, slot: found.slot)
            }
        }

        private static func isAuthority(_ certificate: X509.Certificate) -> Bool {
            guard case .isCertificateAuthority = try? certificate.extensions.basicConstraints else { return false }
            return true
        }
    }

    extension CardCertificate {
        /// "RSA 2048", "EC 256": the type and size of the key (the diagnostics).
        public var keyDescription: String? {
            guard let der, let certificate = try? Certificate(derEncoded: Array(der)) else { return nil }
            return Self.keyType(described: String(describing: certificate.publicKey))
        }

        /// A certificate read from the card (`PKCS11CardReading`), where no system store describes it
        /// (on macOS the keychain does): the holder from the subject's common name, the validity and
        /// the extended key usages. `nil` if it is not an X.509 certificate.
        public init?(der: Data, slot: UInt) {
            guard let certificate = try? Certificate(derEncoded: Array(der)) else { return nil }
            self.init(certificate, der: der, slot: slot)
        }

        init(_ certificate: Certificate, der: Data, slot: UInt) {
            let commonName = certificate.subject.lazy.flatMap { $0 }
                .filter { $0.type == .RDNAttributeType.commonName }.compactMap { Self.text(of: $0.value) }.first
            self.init(
                tokenID: "pkcs11:slot-\(slot)",
                holderName: commonName ?? "\(certificate.subject)",
                sha1: Insecure.SHA1.hash(data: der).lowercaseHex,
                extendedKeyUsages: Self.extendedKeyUsages(of: certificate),
                notBefore: certificate.notValidBefore, notAfter: certificate.notValidAfter, der: der)
        }

        /// A name as text: also the encodings swift-certificates leaves as raw values (BMPString is
        /// common for names with diacritics from older certification authorities).
        static func text(of value: RelativeDistinguishedName.Attribute.Value) -> String? {
            if let text = String(value) { return text }
            let any = ASN1Any(value)
            if let bmp = try? ASN1BMPString(asn1Any: any) {
                return String(bytes: bmp.bytes, encoding: .utf16BigEndian)
            }
            if let universal = try? ASN1UniversalString(asn1Any: any) {
                return String(bytes: universal.bytes, encoding: .utf32BigEndian)
            }
            if let teletex = try? ASN1TeletexString(asn1Any: any) {
                return String(bytes: teletex.bytes, encoding: .isoLatin1)  // in practice Latin-1
            }
            return nil
        }

        /// The usages' object identifiers DER encoded without tag and length (as macOS gives them).
        private static func extendedKeyUsages(of certificate: Certificate) -> [Data] {
            guard let usages = certificate.extensions[oid: .X509ExtensionID.extendedKeyUsage],
                let identifiers = try? DER.sequence(
                    of: ASN1ObjectIdentifier.self, identifier: .sequence, rootNode: DER.parse(usages.value))
            else { return [] }
            return identifiers.compactMap { identifier in
                var serializer = DER.Serializer()
                guard (try? serializer.serialize(identifier)) != nil,
                    let node = try? DER.parse(serializer.serializedBytes),
                    case .primitive(let content) = node.content
                else { return nil }
                return Data(content)
            }
        }
    }
#endif
